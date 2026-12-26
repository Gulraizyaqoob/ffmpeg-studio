// Image Studio Pro — lib/widgets/image_studio_properties_panel.dart
// Right Sidebar: Properties, Live Smart Filters, Cutout, Color/Curves, AI Studio, Text Styles & Batch Export
part of 'image_editor_studio.dart';

extension _ImageEditorStudioPropertiesPanel on _ImageEditorStudioState {
  double? _inferDefaultResetForSlider(
    String label,
    double min,
    double max,
    String? suffix,
  ) {
    final low = label.toLowerCase();
    if (low == 'scale' ||
        (low == 'contrast' && min > 0.0) ||
        (low == 'saturation' && min >= 0.0) ||
        low == 'lut mix' ||
        low == 'layer opacity' ||
        low == 'flow' ||
        low == 'whites') {
      return 1.0.clamp(min, max);
    }
    if (low == 'line space') return 1.20.clamp(min, max);
    if (low == 'quality') return 92.0.clamp(min, max);
    if (low == 'hardness') return 0.85.clamp(min, max);
    if (low == 'angle' || low == 'light angle') {
      return (low == 'light angle' ? 120.0 : 135.0).clamp(min, max);
    }
    if (low == 'pos x') return 0.50.clamp(min, max);
    if (low == 'pos y') return 0.30.clamp(min, max);
    if (min < 0.0 && max > 0.0) return 0.0;
    if (min == 0.0 &&
        (low.contains('blur') ||
            low.contains('vignette') ||
            low.contains('sharpen') ||
            low.contains('denoise') ||
            low.contains('grain') ||
            low.contains('bloom') ||
            low.contains('halation') ||
            low.contains('feather') ||
            low.contains('smooth') ||
            low.contains('spill') ||
            low.contains('top') ||
            low.contains('bottom') ||
            low.contains('left') ||
            low.contains('right') ||
            low.contains('blacks') ||
            low.contains('outline') ||
            low.contains('stroke') ||
            low.contains('radius') ||
            low.contains('distance'))) {
      return 0.0;
    }
    return null;
  }

  Widget _miniSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    String? suffix,
    Color activeColor = _proAccent,
    bool recordUndo = true,
    double? resetValue,
  }) {
    final isFracPct = suffix == '%' && max <= 10.0;
    final valStr = isFracPct
        ? '${(value * 100).round()}%'
        : '${value.toStringAsFixed(value.abs() < 10 && suffix != 'px' && suffix != '%' && suffix != '×' ? 2 : 0)}${suffix ?? ''}';
    final effReset =
        resetValue ?? _inferDefaultResetForSlider(label, min, max, suffix);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: SizedBox(
        height: 22,
        child: Row(
          children: [
            SizedBox(
              width: 68,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 10.0, color: _proTextMuted),
              ),
            ),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 2.0,
                  activeTrackColor: activeColor,
                  inactiveTrackColor: const Color(0xFF3A3E48),
                  thumbColor: const Color(0xFFF3F4F6),
                  thumbShape:
                      const RoundSliderThumbShape(enabledThumbRadius: 4.5),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  onChangeStart: recordUndo
                      ? (_) => _pushUndo('Adjust $label')
                      : null,
                  onChanged: onChanged,
                ),
              ),
            ),
            const SizedBox(width: 5),
            _PsEditableNumericBox(
              value: value,
              min: min,
              max: max,
              suffix: suffix,
              displayText: valStr,
              resetValue: effReset,
              onStepStart: recordUndo ? () => _pushUndo('Adjust $label') : null,
              onStepChange: onChanged,
              onCommit: (nextVal) {
                if (recordUndo) _pushUndo('Set $label');
                onChanged(nextVal);
                _studioFocusNode.requestFocus();
              },
              onReset: (rstVal) {
                if (recordUndo) _pushUndo('Reset $label');
                onChanged(rstVal);
                _studioFocusNode.requestFocus();
              },
              onCancel: () => _studioFocusNode.requestFocus(),
            ),
          ],
        ),
      ),
    );
  }

  /// Unified Photoshop Unlimited Multi-Stop Gradient Editor (5 Styles + Interactive Stop Bar + Reverse + Angle + 12 Presets!)
  /// Used identically in Gradient Tool, Canvas Background Gradient, Layer Styles (fx) Gradient Overlay & Text Gradient!
  Widget _buildProMultiStopGradientEditor({
    required List<Color> colors,
    required List<double> stops,
    required String style,
    required bool reverse,
    required double angleDeg,
    required int selectedStopIdx,
    required ValueChanged<int> onSelectStop,
    required void Function(List<Color> newColors, List<double> newStops) onStopsChanged,
    required ValueChanged<String> onStyleChanged,
    required ValueChanged<bool> onReverseChanged,
    required ValueChanged<double> onAngleChanged,
    required void Function(_PsGradientPresetItem preset) onApplyPreset,
    VoidCallback? onResetGradient,
    bool showDiamondStyle = true,
    bool showPresets = true,
    bool recordUndo = true,
    double defaultAngleDeg = 135.0,
  }) {
    final List<Color> gCols = colors.length >= 2
        ? colors
        : const [Color(0xFF06B6D4), Color(0xFFA855F7)];
    final List<double> gStps = stops.length == gCols.length
        ? stops
        : List.generate(
            gCols.length,
            (i) => i / math.max(1, gCols.length - 1),
          );
    final int selStop = selectedStopIdx.clamp(0, gCols.length - 1);

    final styleDefs = <(String, IconData, String)>[
      ('linear', Icons.linear_scale_rounded, 'Linear'),
      ('radial', Icons.radio_button_checked_rounded, 'Radial'),
      ('angle', Icons.rotate_right_rounded, 'Angle'),
      ('reflected', Icons.compare_arrows_rounded, 'Reflect'),
      if (showDiamondStyle) ('diamond', Icons.diamond_outlined, 'Diamond'),
    ];

    final sortedPreview = List.generate(
      gCols.length,
      (i) => (c: gCols[i], s: gStps[i].clamp(0.0, 1.0)),
    )..sort((a, b) => a.s.compareTo(b.s));
    final previewColors = reverse
        ? sortedPreview.map((e) => e.c).toList().reversed.toList()
        : sortedPreview.map((e) => e.c).toList();
    final previewStops = reverse
        ? sortedPreview
            .map((e) => (1.0 - e.s).clamp(0.0, 1.0))
            .toList()
            .reversed
            .toList()
        : sortedPreview.map((e) => e.s).toList();

    final bool canDeleteStop = gCols.length > 2;

    void deleteStopAt(int idx) {
      if (gCols.length <= 2 || idx < 0 || idx >= gCols.length) return;
      final nc = List<Color>.from(gCols)..removeAt(idx);
      final ns = List<double>.from(gStps)..removeAt(idx);
      final nextSel = (idx >= nc.length ? nc.length - 1 : idx)
          .clamp(0, nc.length - 1);
      onSelectStop(nextSel);
      onStopsChanged(nc, ns);
    }

    void duplicateStopAt(int idx) {
      if (idx < 0 || idx >= gCols.length) return;
      final pos = (gStps[idx] + 0.08).clamp(0.02, 0.98);
      final nc = List<Color>.from(gCols)..add(gCols[idx]);
      final ns = List<double>.from(gStps)..add(pos);
      onSelectStop(nc.length - 1);
      onStopsChanged(nc, ns);
    }

    void pickColorForStop(int idx) {
      if (idx < 0 || idx >= gCols.length) return;
      onSelectStop(idx);
      _showPsColorPickerDialog(
        title: 'Pin #${idx + 1} Color (${(gStps[idx] * 100).round()}%)',
        initialColor: gCols[idx],
        onPicked: (c) {
          final nc = List<Color>.from(gCols)..[idx] = c;
          onStopsChanged(nc, List<double>.from(gStps));
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 5 PHOTOSHOP GRADIENT STYLES
        Row(
          children: [
            for (final gs in styleDefs)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: Tooltip(
                    message: '${gs.$3} Gradient',
                    child: InkWell(
                      onTap: () => onStyleChanged(gs.$1),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 34,
                        decoration: BoxDecoration(
                          color: style == gs.$1 ? _proAccent : _proBgControl,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color:
                                style == gs.$1 ? _proAccentLight : _proBorder,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(gs.$2,
                                size: 13,
                                color: style == gs.$1
                                    ? Colors.white
                                    : _proTextMuted),
                            Text(
                              gs.$3,
                              style: TextStyle(
                                fontSize: 8.0,
                                fontWeight: style == gs.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: style == gs.$1
                                    ? Colors.white
                                    : _proTextMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),

        // 2. MULTI-STOP GRADIENT BAR HEADER + COUNT + REVERSE + ADD + DELETE + RESET
        Row(
          children: [
            Expanded(
              child: Text(
                canDeleteStop
                    ? 'STOPS (${gCols.length}) • Drag pin down or click × to remove'
                    : 'STOPS (${gCols.length}) • Click bar to add color pin',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 8.3,
                  fontWeight: FontWeight.w700,
                  color: _proTextMuted,
                ),
              ),
            ),
            Tooltip(
              message: 'Add Color Pin (+)',
              child: InkWell(
                onTap: () {
                  final pos = ((gStps[selStop] + 0.15) % 0.90).clamp(0.05, 0.95);
                  final sampled = _PsMultiStopGradHelper.sampleColorAt(
                      gCols, gStps, pos);
                  final nc = List<Color>.from(gCols)..add(sampled);
                  final ns = List<double>.from(gStps)..add(pos);
                  onSelectStop(nc.length - 1);
                  onStopsChanged(nc, ns);
                },
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: _proBgControl,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _proBorder),
                  ),
                  child: const Text('+ Pin',
                      style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w600,
                          color: _proAccentLight)),
                ),
              ),
            ),
            if (canDeleteStop) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: 'Delete Selected Pin #${selStop + 1} (or drag pin down)',
                child: InkWell(
                  onTap: () => deleteStopAt(selStop),
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                    decoration: BoxDecoration(
                      color: _proDanger.withAlpha(36),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _proDanger.withAlpha(170)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.delete_outline_rounded,
                            size: 11.5, color: _proDanger),
                        SizedBox(width: 2),
                        Text('Del',
                            style: TextStyle(
                                fontSize: 8.4,
                                fontWeight: FontWeight.w700,
                                color: _proDanger)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            Tooltip(
              message: 'Reverse Gradient Direction',
              child: InkWell(
                onTap: () => onReverseChanged(!reverse),
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  decoration: BoxDecoration(
                    color: reverse ? _proAccent : _proBgControl,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(
                        color: reverse ? _proAccentLight : _proBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.swap_horiz_rounded,
                          size: 11.5,
                          color: reverse ? Colors.white : _proTextMuted),
                      const SizedBox(width: 2),
                      Text('Rev',
                          style: TextStyle(
                              fontSize: 8.4,
                              fontWeight: FontWeight.w600,
                              color: reverse ? Colors.white : _proTextMuted)),
                    ],
                  ),
                ),
              ),
            ),
            if (onResetGradient != null) ...[
              const SizedBox(width: 4),
              Tooltip(
                message: 'Reset Gradient',
                child: InkWell(
                  onTap: onResetGradient,
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      color: _proBgControl,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: _proBorder),
                    ),
                    child: const Icon(Icons.replay_rounded,
                        size: 11.5, color: _proTextMuted),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),

        // 3. INTERACTIVE UNLIMITED MULTI-STOP GRADIENT BAR
        //    - Click gradient bar to add pin
        //    - Drag pin Left/Right to reposition
        //    - Drag pin Downward off the bar (Photoshop style!) to delete pin
        //    - Click × badge on pin OR Click/Right-Click pin for menu -> Delete / Recolor / Duplicate
        _PsInteractiveGradientStopsBar(
          colors: gCols,
          stops: gStps,
          previewColors: previewColors,
          previewStops: previewStops,
          reverse: reverse,
          selectedStopIdx: selStop,
          onSelectStop: onSelectStop,
          onAddStopAt: (pos) {
            final sampled =
                _PsMultiStopGradHelper.sampleColorAt(gCols, gStps, pos);
            final nc = List<Color>.from(gCols)..add(sampled);
            final ns = List<double>.from(gStps)..add(pos);
            onSelectStop(nc.length - 1);
            onStopsChanged(nc, ns);
          },
          onMoveStop: (idx, nextPos) {
            final ns = List<double>.from(gStps)..[idx] = nextPos;
            onSelectStop(idx);
            onStopsChanged(List<Color>.from(gCols), ns);
          },
          onDeleteStop: deleteStopAt,
          onDuplicateStop: duplicateStopAt,
          onPickStopColor: pickColorForStop,
        ),
        const SizedBox(height: 4),

        // 4. SELECTED STOP COLOR PICKER + POSITION % + DELETE PIN BUTTON
        Row(
          children: [
            Expanded(
              child: StudioColorSwatchButton(
                label:
                    'Pin #${selStop + 1} (${(gStps[selStop] * 100).round()}%)',
                color: gCols[selStop],
                onColorPicked: (c) {
                  final nc = List<Color>.from(gCols)..[selStop] = c;
                  onStopsChanged(nc, List<double>.from(gStps));
                },
              ),
            ),
            const SizedBox(width: 5),
            Tooltip(
              message: canDeleteStop
                  ? 'Delete Pin #${selStop + 1} (or drag pin downward off bar)'
                  : 'A gradient needs at least 2 color pins',
              child: InkWell(
                onTap: canDeleteStop ? () => deleteStopAt(selStop) : null,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: canDeleteStop
                        ? _proDanger.withAlpha(38)
                        : _proBgControl.withAlpha(120),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: canDeleteStop
                          ? _proDanger.withAlpha(190)
                          : _proBorder,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.delete_outline_rounded,
                        size: 13.5,
                        color: canDeleteStop ? _proDanger : _proTextDim,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        canDeleteStop
                            ? 'Delete #${selStop + 1}'
                            : 'Min 2',
                        style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          color: canDeleteStop ? _proDanger : _proTextDim,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),

        // 5. ANGLE SLIDER (WITH ENTER COMMIT + RESET!)
        _miniSlider(
          'Angle',
          angleDeg,
          0,
          360,
          onAngleChanged,
          suffix: '°',
          recordUndo: recordUndo,
          resetValue: defaultAngleDeg,
        ),

        // 6. 12 PRO MULTI-STOP GRADIENT PRESETS (1-CLICK)
        if (showPresets) ...[
          const SizedBox(height: 5),
          const Text(
            'PRO GRADIENT PRESETS (1-CLICK)',
            style: TextStyle(
              fontSize: 8.8,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              color: _proTextMuted,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final gp in _PsMultiStopGradHelper.presets)
                Tooltip(
                  message: '${gp.name} (${gp.colors.length} colors • ${gp.style})',
                  child: InkWell(
                    onTap: () => onApplyPreset(gp),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      width: 40,
                      height: 20,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: Colors.white24),
                        gradient: LinearGradient(
                          colors: gp.colors,
                          stops: gp.stops,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildRightToolsTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    final imgTarget = _targetImageLayer;
    final maskTarget = sel ?? imgTarget;

    final activeHeaderLabel = (sel?.isSealLayer == true)
        ? 'SEAL / STAMP PROPERTIES'
        : (_activeTool == PsTool.text || sel?.type == 'text')
            ? 'TYPE LAYER PROPERTIES'
            : 'PROPERTIES • ${_activeTool.name.toUpperCase()} TOOL';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. ACTIVE TOOL / LAYER PROPERTIES ALWAYS AT THE VERY TOP (Photoshop Style!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    (sel?.isSealLayer == true)
                        ? Icons.verified_outlined
                        : (_activeTool == PsTool.text || sel?.type == 'text')
                            ? Icons.title_rounded
                            : Icons.tune_rounded,
                    size: 14,
                    color: (sel?.isSealLayer == true)
                        ? const Color(0xFFF472B6)
                        : const Color(0xFF22D3EE),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      activeHeaderLabel,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.4,
                        color: _proText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // LIVE-EDITABLE SEAL / STAMP PROPERTIES PANEL (Full Text, Style, Color & Size Editing!)
              if (sel != null && sel.isSealLayer) ...[
                _PsSealPropertiesEditor(
                  key: ValueKey('seal_props_${sel.id}'),
                  layer: sel,
                  onApplyLive: ({bool recordUndo = false}) {
                    _rerenderSealLayer(sel, recordUndo: recordUndo);
                  },
                ),
                const SizedBox(height: 8),
                const Divider(height: 1, color: _proBorder),
                const SizedBox(height: 6),
              ],

              // BRUSH, ERASER & NON-DESTRUCTIVE MASK CONTROLS (Unlimited Size + Hardness + Flow!)
              if (_activeTool == PsTool.brush || _activeTool == PsTool.eraser) ...[
                if (sel != null && sel.hasMask && sel.type != 'paint') ...[
                  Container(
                    padding: const EdgeInsets.all(6),
                    margin: const EdgeInsets.only(bottom: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: _maskBrushReveal
                            ? const Color(0xFF10B981).withAlpha(140)
                            : const Color(0xFFF59E0B).withAlpha(150),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(
                                  child: Text('Hide / Erase (Black)',
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                                selected: !_maskBrushReveal,
                                selectedColor: _proAccent,
                                onSelected: (_) => _set(() {
                                  _editingMask = true;
                                  _maskBrushReveal = false;
                                  _activeTool = PsTool.brush;
                                  _statusText =
                                      'Mask Brush: BLACK (Hide / Erase) — rub on canvas to hide!';
                                }),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: ChoiceChip(
                                label: const Center(
                                  child: Text('Reveal (White)',
                                      style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.bold)),
                                ),
                                selected: _maskBrushReveal,
                                selectedColor: _proAccent,
                                onSelected: (_) => _set(() {
                                  _editingMask = true;
                                  _maskBrushReveal = true;
                                  _activeTool = PsTool.brush;
                                  _statusText =
                                      'Mask Brush: WHITE (Reveal) — rub on canvas to restore!';
                                }),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        StudioCompactToggle(
                          label: 'Show Red Mask Overlay (\\)',
                          value: _showMaskOverlay,
                          activeColor: const Color(0xFFEF4444),
                          onChanged: (v) {
                            _set(() => _showMaskOverlay = v);
                            _canvasTickNotifier.value++;
                          },
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  _pushUndo();
                                  _set(() {
                                    sel.maskInverted = !sel.maskInverted;
                                    sel.invalidateMaskCache();
                                  });
                                  _canvasTickNotifier.value++;
                                },
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 24),
                                  padding: EdgeInsets.zero,
                                ),
                                child: const Text('Invert Mask',
                                    style: TextStyle(fontSize: 9.2)),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () {
                                  _pushUndo();
                                  _set(() { sel.maskStrokes.clear(); sel.invalidateMaskCache(); });
                                  _canvasTickNotifier.value++;
                                },
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 24),
                                  padding: EdgeInsets.zero,
                                ),
                                child: const Text('Reset Mask',
                                    style: TextStyle(fontSize: 9.2)),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                // UNLIMITED BRUSH SIZE (Slider 1..1500px + Direct Custom PX Input up to 3000px + Quick Pills!)
                Row(
                  children: [
                    const SizedBox(
                      width: 64,
                      child: Text('Size',
                          style: TextStyle(fontSize: 10.2, color: Colors.white70)),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 2.4,
                          thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5.0),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          value: _brushSize.clamp(1.0, 1500.0),
                          min: 1.0,
                          max: 1500.0,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: (v) => _setBrushSize(v),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Builder(builder: (_) {
                      void commitBrushSize() {
                        final v = double.tryParse(_brushSizeCtrl.text.trim());
                        if (v != null) _setBrushSize(v);
                        _studioFocusNode.requestFocus();
                      }
                      _brushSizeFocusNode.onKeyEvent = (_, ev) =>
                          _handlePsNumericArrowKey(
                            event: ev,
                            controller: _brushSizeCtrl,
                            fallbackValue: _brushSize,
                            min: 1.0,
                            max: 3000.0,
                            onEscape: () => _studioFocusNode.requestFocus(),
                            onSubmit: commitBrushSize,
                            onValueStepped: (v) {
                              _set(() => _brushSize = v);
                              _cursorPosNotifier.value =
                                  _cursorPosNotifier.value;
                            },
                          );
                      final bool brushCanReset = (_brushSize - 60.0).abs() > 0.5;
                      return Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 54,
                            height: 24,
                            child: TextField(
                              controller: _brushSizeCtrl,
                              focusNode: _brushSizeFocusNode,
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                fontSize: 10.2,
                                fontFamily: 'Consolas',
                                color: Color(0xFF67E8F9),
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                suffixText: 'px',
                                suffixStyle: TextStyle(
                                    fontSize: 8.5, color: Colors.white38),
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 3),
                              ),
                              onSubmitted: (_) => commitBrushSize(),
                              onChanged: (raw) {
                                final v = double.tryParse(raw.trim());
                                if (v != null && v >= 1 && v <= 3000) {
                                  _set(() => _brushSize = v);
                                  _cursorPosNotifier.value =
                                      _cursorPosNotifier.value;
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 2),
                          Tooltip(
                            message: 'Reset Brush Size to 60px',
                            child: InkWell(
                              onTap: brushCanReset
                                  ? () => _setBrushSize(60.0)
                                  : null,
                              borderRadius: BorderRadius.circular(3),
                              child: Padding(
                                padding: const EdgeInsets.all(2),
                                child: Icon(
                                  Icons.replay_rounded,
                                  size: 12,
                                  color: brushCanReset
                                      ? _proAccentLight
                                      : _proTextDim.withAlpha(90),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 3,
                  children: [
                    for (final sz in const [20, 80, 200, 500, 1000])
                      InkWell(
                        onTap: () => _setBrushSize(sz.toDouble()),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: (_brushSize - sz).abs() < 4
                                ? const Color(0xFF06B6D4).withAlpha(50)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: (_brushSize - sz).abs() < 4
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Text('${sz}px',
                              style: const TextStyle(
                                  fontSize: 8.8,
                                  fontFamily: 'Consolas',
                                  color: Colors.white70)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),

                // PHOTOSHOP BRUSH HARDNESS (0% = Soft Gradual Rub, 100% = Hard 1-Swipe Complete Remove!)
                _miniSlider(
                  'Hardness',
                  _brushHardness,
                  0.0,
                  1.0,
                  (v) {
                    _PsBrushSpriteCache.prewarm(v);
                    _set(() => _brushHardness = v);
                  },
                  suffix: '%',
                  activeColor: const Color(0xFFF59E0B),
                ),
                Row(
                  children: [
                    for (final hp in const [
                      (0.0, '0% Soft'),
                      (0.5, '50% Med'),
                      (1.0, '100% Hard'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: InkWell(
                            onTap: () => _set(() => _brushHardness = hp.$1),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: (_brushHardness - hp.$1).abs() < 0.04
                                    ? const Color(0xFFF59E0B).withAlpha(55)
                                    : th.bgSurface,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: (_brushHardness - hp.$1).abs() < 0.04
                                      ? const Color(0xFFFBBF24)
                                      : th.border,
                                ),
                              ),
                              child: Text(hp.$2,
                                  style: const TextStyle(
                                      fontSize: 8.8,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white70)),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),

                _miniSlider('Opacity', _brushOpacity, 0.05, 1.0,
                    (v) => _set(() => _brushOpacity = v),
                    suffix: '%'),
                _miniSlider('Flow', _brushFlow, 0.10, 1.0,
                    (v) => _set(() => _brushFlow = v),
                    suffix: '%', activeColor: const Color(0xFFA855F7)),
                if (!_editingMask &&
                    !(sel != null && sel.hasMask && sel.type != 'paint') &&
                    _activeTool == PsTool.brush)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: StudioColorSwatchButton(
                      label: 'Brush Color',
                      color: _activeColor,
                      onColorPicked: (c) => _set(() => _activeColor = c),
                    ),
                  ),
              ],

              // PEN TOOL (P) & CURVATURE PEN TOOL (Shift+P) CONTROLS
              if (_activeTool == PsTool.pen || _activeTool == PsTool.curvature) ...[
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Pen (P)', style: TextStyle(fontSize: 9.8))),
                        selected: _activeTool == PsTool.pen,
                        selectedColor: _proAccent,
                        onSelected: (_) => _set(() {
                          _activeTool = PsTool.pen;
                          _lastPenSubTool = PsTool.pen;
                        }),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Curvature (Shift+P)',
                                style: TextStyle(fontSize: 9.5))),
                        selected: _activeTool == PsTool.curvature,
                        selectedColor: _proAccent,
                        onSelected: (_) => _set(() {
                          _activeTool = PsTool.curvature;
                          _lastPenSubTool = PsTool.curvature;
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _activeTool == PsTool.curvature
                      ? 'Curvature (${_penNodes.length} pts • ${_penPathClosed ? "CLOSED" : "Open"}): Drag any edge to bend smoothly • Click green start anchor to close!'
                      : 'Pen (${_penNodes.length} pts • ${_penPathClosed ? "CLOSED" : "Open"}): Click=Corner, Drag=Curve • Click green start anchor to close!',
                  style: const TextStyle(fontSize: 9.6, color: Colors.white60),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Mask Keep Inside',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: false),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Cut Out Inside',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : _convertPenPathToVectorShape,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Create Shape',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    if (_penNodes.length >= 3 && !_penPathClosed)
                      OutlinedButton(
                        onPressed: () => _set(() {
                          _penPathClosed = true;
                          _statusText = 'Path Closed!';
                        }),
                        child: const Text('Close',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: _penNodes.isEmpty ? null : _clearPenPath,
                      child: const Text('New', style: TextStyle(fontSize: 9.6)),
                    ),
                  ],
                ),
              ],

              // SYMMETRY / MIRROR DRAWING MODE + PATTERN FILL (Photoshop!)
              if (_activeTool == PsTool.brush) ...[
                const SizedBox(height: 6),
                const Text(
                  'SYMMETRY / MIRROR DRAWING',
                  style: TextStyle(
                    fontSize: 9.0,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: _proTextMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final sm in const [
                      ('off', 'Off'),
                      ('vertical', 'Mirror V'),
                      ('horizontal', 'Mirror H'),
                      ('quad', '4-Way'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: InkWell(
                            onTap: () {
                              _set(() => _brushSymmetryMode = sm.$1);
                              _scheduleCanvasTick();
                            },
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 23,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _brushSymmetryMode == sm.$1 ? _proAccent : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _brushSymmetryMode == sm.$1 ? _proAccentLight : _proBorder,
                                ),
                              ),
                              child: Text(
                                sm.$2,
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight: _brushSymmetryMode == sm.$1 ? FontWeight.w700 : FontWeight.w500,
                                  color: _brushSymmetryMode == sm.$1 ? Colors.white : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],

              // MARQUEE SELECTION TOOL CONTROLS (Rectangle / Circle + New / Add / Subtract / Intersect!)
              if (_activeTool == PsTool.marquee) ...[
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Rectangle', style: TextStyle(fontSize: 10))),
                        selected: !_marqueeIsEllipse,
                        onSelected: (_) =>
                            _set(() => _marqueeIsEllipse = false),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(
                            child: Text('Circle / Oval', style: TextStyle(fontSize: 10))),
                        selected: _marqueeIsEllipse,
                        onSelected: (_) =>
                            _set(() => _marqueeIsEllipse = true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final bm in const [
                      ('new', 'New'),
                      ('add', 'Add +'),
                      ('subtract', 'Sub −'),
                      ('intersect', 'Int ∩'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: InkWell(
                            onTap: () =>
                                _set(() => _selectionBoolMode = bm.$1),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _selectionBoolMode == bm.$1
                                    ? _proAccent
                                    : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _selectionBoolMode == bm.$1
                                      ? _proAccentLight
                                      : _proBorder,
                                ),
                              ),
                              child: Text(
                                bm.$2,
                                style: TextStyle(
                                  fontSize: 9.3,
                                  fontWeight: _selectionBoolMode == bm.$1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _selectionBoolMode == bm.$1
                                      ? Colors.white
                                      : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: !_hasActiveSelection
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Mask Inside',
                            style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: !_hasActiveSelection
                            ? null
                            : () => _applyPathOrSelectionAsMask(keepInside: false),
                        child: const Text('Hide Inside',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Deselect (${_sc('select_deselect')})',
                      visualDensity: VisualDensity.compact,
                      onPressed: !_hasActiveSelection
                          ? null
                          : _deselectAllSelections,
                      icon: const Icon(Icons.close_rounded, size: 15),
                    ),
                  ],
                ),
              ],

              // SHAPE TOOL CONTROLS (Fill, Stroke, Corner Radius, Shape Kind)
              if (_activeTool == PsTool.shape ||
                  (sel != null && sel.type == 'shape')) ...[
                // Photoshop Custom Shapes Category Tabs (Basic, Arrows, Nature & Trees, Animals, Badges)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final cat in PsCustomShapesLibrary.categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: InkWell(
                            onTap: () =>
                                _set(() => _shapeCategoryFilter = cat),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 3),
                              decoration: BoxDecoration(
                                color: _shapeCategoryFilter == cat
                                    ? _proAccent
                                    : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _shapeCategoryFilter == cat
                                      ? _proAccent
                                      : _proBorder,
                                ),
                              ),
                              child: Text(
                                cat,
                                style: TextStyle(
                                  fontSize: 8.8,
                                  fontWeight: FontWeight.w600,
                                  color: _shapeCategoryFilter == cat
                                      ? Colors.white
                                      : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                // Visual Silhouette Grid of 38 Photoshop Custom Shapes (Trees, Animals, Arrows, Stars, Badges!)
                Builder(
                  builder: (_) {
                    final curKind = sel?.type == 'shape'
                        ? sel!.shapeKind
                        : _newShapeKind;
                    final filtered = _shapeCategoryFilter == 'All'
                        ? PsCustomShapesLibrary.allShapes
                        : PsCustomShapesLibrary.allShapes
                            .where((s) => s.category == _shapeCategoryFilter)
                            .toList();
                    return ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 168),
                      child: SingleChildScrollView(
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final sp in filtered)
                              Tooltip(
                                message: '${sp.label} (${sp.category})',
                                child: InkWell(
                                  onTap: () {
                                    _set(() {
                                      _newShapeKind = sp.id;
                                      if (sel != null && sel.type == 'shape') {
                                        _pushUndo('Shape: ${sp.label}');
                                        sel.shapeKind = sp.id;
                                      }
                                    });
                                    _scheduleCanvasTick();
                                  },
                                  borderRadius: BorderRadius.circular(5),
                                  child: Container(
                                    width: 44,
                                    height: 40,
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: curKind == sp.id
                                          ? _proAccent.withAlpha(55)
                                          : _proBgHeader,
                                      borderRadius: BorderRadius.circular(5),
                                      border: Border.all(
                                        color: curKind == sp.id
                                            ? _proAccentLight
                                            : _proBorder,
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        PsCustomShapeThumb(
                                          shapeKind: sp.id,
                                          size: 20,
                                          color: curKind == sp.id
                                              ? Colors.white
                                              : _proTextMuted,
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          sp.label.split(' ').first,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                              fontSize: 7.2,
                                              color: _proTextDim),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Fill',
                        color: sel?.type == 'shape' ? sel!.fillColor : _activeColor,
                        onColorPicked: (c) => _set(() {
                          _activeColor = c;
                          if (sel != null && sel.type == 'shape') {
                            _pushUndo();
                            sel.fillColor = c;
                            sel.hasFill = true;
                          }
                        }),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Stroke',
                        color: sel?.type == 'shape'
                            ? sel!.strokeColor
                            : _secondaryColor,
                        onColorPicked: (c) => _set(() {
                          _secondaryColor = c;
                          if (sel != null && sel.type == 'shape') {
                            _pushUndo();
                            sel.strokeColor = c;
                          }
                        }),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Stroke W',
                  sel?.type == 'shape' ? sel!.strokeWidth : _newShapeStrokeWidth,
                  0,
                  40,
                  (v) => _set(() {
                    _newShapeStrokeWidth = v;
                    if (sel != null && sel.type == 'shape') sel.strokeWidth = v;
                  }),
                  suffix: 'px',
                ),
                _miniSlider(
                  'Radius',
                  sel?.type == 'shape' ? sel!.cornerRadius : _newShapeCornerRadius,
                  0,
                  180,
                  (v) => _set(() {
                    _newShapeCornerRadius = v;
                    if (sel != null && sel.type == 'shape') sel.cornerRadius = v;
                  }),
                  suffix: 'px',
                ),
                if (sel != null && sel.type == 'shape' && !sel.locked)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: OutlinedButton.icon(
                      onPressed: () => _enterVectorShapeAnchorEditMode(sel),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF22D3EE)),
                        foregroundColor: const Color(0xFF67E8F9),
                        minimumSize: const Size(0, 27),
                      ),
                      icon: const Icon(Icons.timeline_rounded,
                          size: 14, color: Color(0xFF22D3EE)),
                      label: Text(
                        sel.vectorPenNodes.isNotEmpty
                            ? 'Edit Vector Path Anchors (${sel.vectorPenNodes.length} pts)'
                            : 'Edit Vector Path Anchors (Double-Click Shape)',
                        style: const TextStyle(
                            fontSize: 9.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                if (_activeTool == PsTool.shape)
                  ElevatedButton.icon(
                    onPressed: () => _addShapeLayer(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _proAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                    ),
                    icon: const Icon(Icons.add_rounded, size: 14),
                    label: const Text('Insert Shape Layer (or Drag on Canvas)',
                        style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
                  ),
              ],

              // PRO PHOTOSHOP GRADIENT TOOL CONTROLS (Unified Unlimited Multi-Stop + 5 Styles + Reverse + Angle + 12 Presets!)
              if (_activeTool == PsTool.gradient ||
                  (sel != null && sel.type == 'gradient')) ...() {
                final gLayer =
                    (sel != null && sel.type == 'gradient') ? sel : null;
                final curStyle = gLayer?.gradStyle ?? _newGradStyle;
                final curRev = gLayer?.gradReverse ?? _newGradReverse;
                final List<Color> gCols =
                    (gLayer != null && gLayer.gradColors.length >= 2)
                        ? gLayer.gradColors
                        : (gLayer != null
                            ? [gLayer.gradColor1, gLayer.gradColor2]
                            : _newGradColors);
                final List<double> gStps =
                    (gLayer != null && gLayer.gradStops.length == gCols.length)
                        ? gLayer.gradStops
                        : (gCols.length == _newGradStops.length
                            ? _newGradStops
                            : List.generate(gCols.length,
                                (i) => i / math.max(1, gCols.length - 1)));

                return <Widget>[
                  const Text(
                    'GRADIENT TOOL (UNLIMITED MULTI-STOP)',
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: _proTextMuted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  _buildProMultiStopGradientEditor(
                    colors: gCols,
                    stops: gStps,
                    style: curStyle,
                    reverse: curRev,
                    angleDeg: _newGradAngleDeg,
                    selectedStopIdx: _selectedGradStopIdx,
                    onSelectStop: (idx) =>
                        _set(() => _selectedGradStopIdx = idx),
                    onStopsChanged: (nc, ns) {
                      if (gLayer != null) _pushUndo('Gradient Stops');
                      _set(() {
                        _newGradColors = List<Color>.from(nc);
                        _newGradStops = List<double>.from(ns);
                        _activeColor = nc.first;
                        _secondaryColor = nc.last;
                        if (gLayer != null) {
                          gLayer.gradColors = List<Color>.from(nc);
                          gLayer.gradStops = List<double>.from(ns);
                          gLayer.gradColor1 = nc.first;
                          gLayer.gradColor2 = nc.last;
                          gLayer.gradHasMidColor = false;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    onStyleChanged: (st) {
                      if (gLayer != null) _pushUndo('Gradient Style');
                      _set(() {
                        _newGradStyle = st;
                        if (gLayer != null) {
                          gLayer.gradStyle = st;
                          gLayer.gradIsRadial = st == 'radial';
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    onReverseChanged: (rev) {
                      if (gLayer != null) _pushUndo('Reverse Gradient');
                      _set(() {
                        _newGradReverse = rev;
                        if (gLayer != null) gLayer.gradReverse = rev;
                      });
                      _scheduleCanvasTick();
                    },
                    onAngleChanged: (deg) {
                      final rad = deg * math.pi / 180.0;
                      final dx = math.cos(rad) * 0.5;
                      final dy = math.sin(rad) * 0.5;
                      _set(() {
                        _newGradAngleDeg = deg;
                        if (gLayer != null) {
                          gLayer.gradStartFrac = Offset(0.5 - dx, 0.5 - dy);
                          gLayer.gradEndFrac = Offset(0.5 + dx, 0.5 + dy);
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    onApplyPreset: (gp) {
                      if (gLayer != null) {
                        _pushUndo('Gradient Preset: ${gp.name}');
                        _set(() {
                          gLayer.gradColors = List<Color>.from(gp.colors);
                          gLayer.gradStops = List<double>.from(gp.stops);
                          gLayer.gradColor1 = gp.colors.first;
                          gLayer.gradColor2 = gp.colors.last;
                          gLayer.gradHasMidColor = false;
                          gLayer.gradStyle = gp.style;
                          gLayer.gradIsRadial = gp.style == 'radial';
                          _newGradColors = List<Color>.from(gp.colors);
                          _newGradStops = List<double>.from(gp.stops);
                          _activeColor = gp.colors.first;
                          _secondaryColor = gp.colors.last;
                          _newGradStyle = gp.style;
                          _selectedGradStopIdx = 0;
                        });
                        _scheduleCanvasTick();
                      } else {
                        _set(() {
                          _newGradColors = List<Color>.from(gp.colors);
                          _newGradStops = List<double>.from(gp.stops);
                          _newGradStyle = gp.style;
                          _activeColor = gp.colors.first;
                          _secondaryColor = gp.colors.last;
                          _selectedGradStopIdx = 0;
                        });
                        _addGradientLayer(styleOverride: gp.style);
                      }
                    },
                    onResetGradient: () {
                      if (gLayer != null) _pushUndo('Reset Gradient');
                      const defC = [Color(0xFF06B6D4), Color(0xFFA855F7)];
                      const defS = [0.0, 1.0];
                      _set(() {
                        _newGradColors = List<Color>.from(defC);
                        _newGradStops = List<double>.from(defS);
                        _newGradStyle = 'linear';
                        _newGradReverse = false;
                        _newGradAngleDeg = 135.0;
                        _selectedGradStopIdx = 0;
                        if (gLayer != null) {
                          gLayer.gradColors = List<Color>.from(defC);
                          gLayer.gradStops = List<double>.from(defS);
                          gLayer.gradColor1 = defC.first;
                          gLayer.gradColor2 = defC.last;
                          gLayer.gradStyle = 'linear';
                          gLayer.gradIsRadial = false;
                          gLayer.gradReverse = false;
                          gLayer.gradStartFrac = const Offset(0.0, 0.0);
                          gLayer.gradEndFrac = const Offset(1.0, 1.0);
                        }
                      });
                      _scheduleCanvasTick();
                    },
                  ),
                  const SizedBox(height: 6),
                  if (gLayer == null)
                    ElevatedButton.icon(
                      onPressed: () => _addGradientLayer(),
                      icon: const Icon(Icons.gradient_rounded, size: 14),
                      label: const Text('Add Gradient Layer (or Drag on Canvas)',
                          style: TextStyle(fontSize: 10)),
                    ),
                ];
              }(),

              // COMPLETE PHOTOSHOP TYPE LAYER PROPERTIES (Character + Type Options + Curve/Warp + Paragraph + Fonts!)
              if (_activeTool == PsTool.text ||
                  _activeTool == PsTool.verticalText ||
                  (_activeTool == PsTool.move && sel != null && sel.type == 'text')) ...() {
                final txtL = (sel != null && sel.type == 'text') ? sel : null;
                final curFontDisp =
                    txtL?.fontDisplayName ?? _defaultFontDisplayName;
                final curFontSize = txtL?.fontSize ?? _defaultFontSize;
                final curWeight = txtL?.fontWeightVal ?? _defaultFontWeightVal;
                final curItalic = txtL?.isItalic ?? _defaultTextItalic;
                final curUnder = txtL?.isUnderline ?? _defaultTextUnderline;
                final curStrike =
                    txtL?.isStrikethrough ?? _defaultTextStrikethrough;
                final curOver = txtL?.isOverline ?? _defaultTextOverline;
                final curCase = txtL?.textCase ?? _defaultTextCase;
                final curLeading = txtL?.lineHeight ?? _defaultLineHeight;
                final curTracking =
                    txtL?.letterSpacing ?? _defaultLetterSpacing;
                final curWordSp = txtL?.wordSpacing ?? _defaultWordSpacing;
                final curAlign = txtL?.textAlign ?? _defaultTextAlign;
                final curRtl = txtL?.isRtl ?? _defaultTextRtl;

                Widget typeOptBtn({
                  required String label,
                  required String tip,
                  required bool active,
                  required VoidCallback onTap,
                  TextDecoration? deco,
                  FontStyle? fStyle,
                }) {
                  return Tooltip(
                    message: tip,
                    child: InkWell(
                      onTap: onTap,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        width: 34,
                        height: 27,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF06B6D4).withAlpha(56)
                              : th.bgSurface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: active
                                ? const Color(0xFF22D3EE)
                                : th.border,
                            width: active ? 1.3 : 0.9,
                          ),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            fontStyle: fStyle,
                            decoration: deco,
                            color: active
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                Widget alignBtn(TextAlign align, IconData icon, String tip) {
                  final active = curAlign == align;
                  return Expanded(
                    child: Tooltip(
                      message: tip,
                      child: InkWell(
                        onTap: () => _set(() {
                          _defaultTextAlign = align;
                          if (txtL != null) txtL.textAlign = align;
                        }),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          height: 27,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: active
                                ? const Color(0xFF06B6D4).withAlpha(56)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: active
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Icon(
                            icon,
                            size: 15,
                            color: active
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return <Widget>[
                  if (txtL != null) ...[
                    TextField(
                      controller: _textEditCtrl,
                      focusNode: _textEditFocusNode,
                      maxLines: 3,
                      minLines: 1,
                      textDirection:
                          txtL.isRtl ? TextDirection.rtl : TextDirection.ltr,
                      style:
                          const TextStyle(fontSize: 11.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Type Text (English / Urdu • Press Enter for multi-line)',
                        isDense: true,
                      ),
                      onChanged: (v) {
                        _pushDebouncedTextUndo('Edit Text');
                        _set(() {
                          txtL.text = v;
                          txtL.name = v.trim().isEmpty
                              ? 'Text'
                              : (v.trim().length > 20
                                  ? '${v.trim().substring(0, 19)}…'
                                  : v.trim());
                          if (RegExp(r'[\u0600-\u06FF]').hasMatch(v)) {
                            txtL.isRtl = true;
                          } else if (RegExp(r'[A-Za-z]').hasMatch(v)) {
                            txtL.isRtl = false;
                          }
                        });
                      },
                    ),
                    const SizedBox(height: 6),
                  ] else ...[
                    ElevatedButton.icon(
                      onPressed: () => _addTextLayerAt(
                          Offset(_docWidth / 2.0, _docHeight / 2.0)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 7),
                      ),
                      icon: const Icon(Icons.title_rounded, size: 14),
                      label: const Text('Add Text Layer (or Click Canvas)',
                          style: TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 7),
                  ],

                  // 1-Click Thumbnail Text Presets Strip
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('youtube'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('YT Bold',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFFFACC15))),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('urdu'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Urdu Nastaleeq',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFF4ADE80))),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _applyThumbnailTextPreset('pop'),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 24),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('Neon Pop',
                              style: TextStyle(
                                  fontSize: 9.2, color: Color(0xFF67E8F9))),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    onPressed: () => _set(() => _rightPanelTab = 1),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFACC15),
                      side: BorderSide(
                          color: const Color(0xFFF59E0B).withAlpha(140)),
                      minimumSize: const Size(0, 26),
                    ),
                    icon: const Icon(Icons.style_rounded, size: 13.5),
                    label: Text(
                      'Browse All ${PsTextStyleLibrary.allStyles.length} Editable Text Styles →',
                      style: const TextStyle(
                          fontSize: 9.6, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const Divider(height: 12),

                  // CHARACTER SECTION (Font Family + Weight/Style + Size + Leading + Tracking + Color)
                  const Text(
                    'CHARACTER',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),

                  // Active Font Display Selector (Click -> System & App Fonts Browser!)
                  InkWell(
                    onTap: _openSystemFontsDialog,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 7),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                            color: const Color(0xFF22D3EE).withAlpha(110)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.font_download_rounded,
                              size: 14, color: Color(0xFF22D3EE)),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              curFontDisp,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11.2,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const Icon(Icons.arrow_drop_down_rounded,
                              size: 18, color: Colors.white70),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),

                  // 3 Font Access Buttons: All System/Urdu Fonts, App Pro Fonts, + Load .TTF/.OTF
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _openSystemFontsDialog,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('System / Urdu',
                              style: TextStyle(fontSize: 9.2)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _openAppStudioFontPicker,
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: const Text('App Pro Fonts',
                              style: TextStyle(fontSize: 9.2)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      OutlinedButton(
                        onPressed: _pickCustomFontFile,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 25),
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                        ),
                        child: const Text('+.TTF',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Font Weight / Style Dropdown + Italic Toggle
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: curWeight,
                          isDense: true,
                          dropdownColor: th.bgPanel,
                          style: const TextStyle(
                              fontSize: 10.8, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'Style / Weight',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(value: 300, child: Text('Light')),
                            DropdownMenuItem(value: 400, child: Text('Regular')),
                            DropdownMenuItem(value: 500, child: Text('Medium')),
                            DropdownMenuItem(value: 600, child: Text('SemiBold')),
                            DropdownMenuItem(value: 700, child: Text('Bold')),
                            DropdownMenuItem(value: 800, child: Text('ExtraBold')),
                            DropdownMenuItem(value: 900, child: Text('Black')),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            _set(() {
                              _defaultFontWeightVal = v;
                              if (txtL != null) {
                                txtL.fontWeightVal = v;
                                txtL.isBold = v >= 600;
                              }
                            });
                          },
                        ),
                      ),
                      const SizedBox(width: 6),
                      typeOptBtn(
                        label: 'I',
                        tip: 'Italic',
                        active: curItalic,
                        fStyle: FontStyle.italic,
                        onTap: () => _set(() {
                          _defaultTextItalic = !curItalic;
                          if (txtL != null) txtL.isItalic = !curItalic;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Unlimited Text Size (8px .. 4000px! Slider up to 1800px + Direct Typing up to 4000px!)
                  Builder(
                    builder: (_) {
                      final fsTxt = curFontSize.round().toString();
                      if (!_fontSizeFocusNode.hasFocus &&
                          _fontSizeCtrl.text != fsTxt) {
                        _fontSizeCtrl.text = fsTxt;
                      }
                      void applyFontSize(double nextSize) {
                        final clamped = nextSize.clamp(8.0, 4000.0);
                        _set(() {
                          _defaultFontSize = clamped;
                          if (txtL != null) {
                            txtL.fontSize = clamped;
                            if (txtL.width < clamped * 1.4) {
                              txtL.width = (clamped * 1.6)
                                  .clamp(txtL.width, math.max(_docWidth * 2.5, 4500.0));
                            }
                            txtL.cachedTextMeasureKey = null;
                          }
                        });
                        _scheduleCanvasTick();
                      }

                      void commitFontSize() {
                        final parsed = double.tryParse(_fontSizeCtrl.text.trim());
                        if (parsed != null) {
                          _pushUndo('Text Size');
                          applyFontSize(parsed);
                        }
                        _studioFocusNode.requestFocus();
                      }
                      _fontSizeFocusNode.onKeyEvent = (_, ev) =>
                          _handlePsNumericArrowKey(
                            event: ev,
                            controller: _fontSizeCtrl,
                            fallbackValue: curFontSize,
                            min: 8.0,
                            max: 4000.0,
                            onEscape: () => _studioFocusNode.requestFocus(),
                            onSubmit: commitFontSize,
                            onValueStepped: (nextSz) {
                              _pushDebouncedTextUndo('Text Size');
                              applyFontSize(nextSz);
                            },
                          );

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const SizedBox(
                                width: 62,
                                child: Text(
                                  'Size (pt)',
                                  style: TextStyle(
                                      fontSize: 9.8, color: _proTextMuted),
                                ),
                              ),
                              Expanded(
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.2,
                                    activeTrackColor: _proAccent,
                                    inactiveTrackColor: const Color(0xFF3A3E48),
                                    thumbColor: Colors.white,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 4.8),
                                    overlayShape: const RoundSliderOverlayShape(
                                        overlayRadius: 9),
                                  ),
                                  child: Slider(
                                    value: curFontSize.clamp(8.0, 1800.0),
                                    min: 8.0,
                                    max: 1800.0,
                                    onChangeStart: (_) => _pushUndo('Text Size'),
                                    onChanged: (v) {
                                      _fontSizeCtrl.text = '${v.round()}';
                                      applyFontSize(v);
                                    },
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 54,
                                height: 24,
                                child: TextField(
                                  controller: _fontSizeCtrl,
                                  focusNode: _fontSizeFocusNode,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 10.2,
                                    fontFamily: 'Consolas',
                                    color: _proText,
                                  ),
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    suffixText: 'px',
                                    suffixStyle: TextStyle(
                                        fontSize: 8.5, color: _proTextDim),
                                    contentPadding: EdgeInsets.symmetric(
                                        horizontal: 4, vertical: 4),
                                  ),
                                  onChanged: (val) {
                                    final parsed = double.tryParse(val.trim());
                                    if (parsed != null && parsed >= 8) {
                                      applyFontSize(parsed);
                                    }
                                  },
                                  onSubmitted: (_) => commitFontSize(),
                                ),
                              ),
                              const SizedBox(width: 2),
                              Tooltip(
                                message: 'Reset Font Size to 86px',
                                child: InkWell(
                                  onTap: (curFontSize - 86.0).abs() > 0.5
                                      ? () {
                                          _pushUndo('Reset Text Size');
                                          _fontSizeCtrl.text = '86';
                                          applyFontSize(86.0);
                                        }
                                      : null,
                                  borderRadius: BorderRadius.circular(3),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.replay_rounded,
                                      size: 12,
                                      color: (curFontSize - 86.0).abs() > 0.5
                                          ? _proAccentLight
                                          : _proTextDim.withAlpha(90),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              for (final pSz in const [48, 120, 300, 700, 1400, 2200])
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 1.5),
                                    child: InkWell(
                                      onTap: () {
                                        _pushUndo('Text Size ${pSz}px');
                                        _fontSizeCtrl.text = '$pSz';
                                        applyFontSize(pSz.toDouble());
                                      },
                                      borderRadius: BorderRadius.circular(3),
                                      child: Container(
                                        height: 19,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: (curFontSize - pSz).abs() < 12
                                              ? _proAccent
                                              : _proBgControl,
                                          borderRadius:
                                              BorderRadius.circular(3),
                                          border: Border.all(
                                              color: _proBorderSubtle),
                                        ),
                                        child: Text(
                                          '$pSz',
                                          style: TextStyle(
                                            fontSize: 8.4,
                                            fontFamily: 'Consolas',
                                            color:
                                                (curFontSize - pSz).abs() < 12
                                                    ? Colors.white
                                                    : _proTextMuted,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                        ],
                      );
                    },
                  ),
                  _miniSlider(
                    'Line Space',
                    curLeading,
                    0.20,
                    4.00,
                    (v) {
                      _set(() {
                        _defaultLineHeight = v;
                        if (txtL != null) {
                          txtL.lineHeight = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'x',
                  ),
                  _miniSlider(
                    'Char Space',
                    curTracking,
                    -100.0,
                    150.0,
                    (v) {
                      _set(() {
                        _defaultLetterSpacing = v;
                        if (txtL != null) {
                          txtL.letterSpacing = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                  _miniSlider(
                    'Word Space',
                    curWordSp,
                    -100.0,
                    150.0,
                    (v) {
                      _set(() {
                        _defaultWordSpacing = v;
                        if (txtL != null) {
                          txtL.wordSpacing = v;
                          txtL.cachedTextMeasureKey = null;
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                  if (txtL != null)
                    _miniSlider(
                      'Wrap Width',
                      txtL.width.clamp(120.0, math.max(_docWidth * 2.5, 4500.0)),
                      120.0,
                      math.max(_docWidth * 2.5, 4500.0),
                      (v) {
                        _set(() {
                          txtL.width = v;
                          txtL.cachedTextMeasureKey = null;
                        });
                        _scheduleCanvasTick();
                      },
                      suffix: 'px',
                    ),

                  const SizedBox(height: 4),
                  // Complete Editable Text FX (Opacity, Fill/Gradient, Stroke, OUTER GLOW, DROP SHADOW, BG Box!)
                  if (txtL != null)
                    _buildTextEffectsEditorControls(txtL, th),

                  const Divider(height: 12),

                  // TEXT ORIENTATION (Horizontal vs Vertical) + CURVED / ROUND TEXT (Arch Up, Smile Down, Circle!)
                  const Text(
                    'ORIENTATION & CURVED TEXT',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Color(0xFF67E8F9),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                            child: Text('Horizontal (→)',
                                style: TextStyle(fontSize: 9.5)),
                          ),
                          selected: !(txtL?.isVertical ??
                              (_activeTool == PsTool.verticalText)),
                          selectedColor: _proAccent,
                          onSelected: (_) => _set(() {
                            _activeTool = PsTool.text;
                            _lastTextSubTool = PsTool.text;
                            if (txtL != null) {
                              _pushUndo('Horizontal Text');
                              txtL.isVertical = false;
                            }
                          }),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                            child: Text('Vertical (↓)',
                                style: TextStyle(fontSize: 9.5)),
                          ),
                          selected: txtL?.isVertical ??
                              (_activeTool == PsTool.verticalText),
                          selectedColor: _proAccent,
                          onSelected: (_) => _set(() {
                            _activeTool = PsTool.verticalText;
                            _lastTextSubTool = PsTool.verticalText;
                            if (txtL != null) {
                              _pushUndo('Vertical Text');
                              txtL.isVertical = true;
                            }
                          }),
                        ),
                      ),
                    ],
                  ),
                  if (txtL != null) ...[
                    const SizedBox(height: 6),
                    _miniSlider(
                      'Curve Bend',
                      txtL.textCurveBend,
                      -100.0,
                      100.0,
                      (v) {
                        _set(() => txtL.textCurveBend = v);
                        _scheduleCanvasTick();
                      },
                      suffix: '%',
                      activeColor: const Color(0xFFF59E0B),
                    ),
                    Row(
                      children: [
                        for (final cp in const [
                          (0.0, 'Straight'),
                          (45.0, 'Arch Up'),
                          (-45.0, 'Smile ↓'),
                          (100.0, 'Circle'),
                        ])
                          Expanded(
                            child: Padding(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 2),
                              child: InkWell(
                                onTap: () {
                                  _pushUndo('Curve Text ${cp.$2}');
                                  _set(() => txtL.textCurveBend = cp.$1);
                                  _scheduleCanvasTick();
                                },
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 3.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: (txtL.textCurveBend - cp.$1).abs() <
                                            2.0
                                        ? const Color(0xFFF59E0B).withAlpha(60)
                                        : th.bgSurface,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color:
                                          (txtL.textCurveBend - cp.$1).abs() <
                                                  2.0
                                              ? const Color(0xFFFACC15)
                                              : th.border,
                                    ),
                                  ),
                                  child: Text(
                                    cp.$2,
                                    style: const TextStyle(
                                        fontSize: 8.8,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white70),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],

                  const Divider(height: 12),

                  // TYPE OPTIONS (All Caps TT, Lowercase tt, Title Tt, Small Caps, Underline, Strikethrough, Overline, RTL)
                  const Text(
                    'TYPE OPTIONS',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      typeOptBtn(
                        label: 'TT',
                        tip: 'ALL CAPS (Uppercase)',
                        active: curCase == 'upper',
                        onTap: () => _set(() {
                          final next = curCase == 'upper' ? 'normal' : 'upper';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'tt',
                        tip: 'lowercase',
                        active: curCase == 'lower',
                        onTap: () => _set(() {
                          final next = curCase == 'lower' ? 'normal' : 'lower';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'Tt',
                        tip: 'Title Case (Capitalize Words)',
                        active: curCase == 'title',
                        onTap: () => _set(() {
                          final next = curCase == 'title' ? 'normal' : 'title';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'Tᴛ',
                        tip: 'Small Caps',
                        active: curCase == 'small_caps',
                        onTap: () => _set(() {
                          final next = curCase == 'small_caps'
                              ? 'normal'
                              : 'small_caps';
                          _defaultTextCase = next;
                          if (txtL != null) txtL.textCase = next;
                        }),
                      ),
                      typeOptBtn(
                        label: 'U',
                        tip: 'Underline',
                        active: curUnder,
                        deco: TextDecoration.underline,
                        onTap: () => _set(() {
                          _defaultTextUnderline = !curUnder;
                          if (txtL != null) txtL.isUnderline = !curUnder;
                        }),
                      ),
                      typeOptBtn(
                        label: 'S',
                        tip: 'Strikethrough',
                        active: curStrike,
                        deco: TextDecoration.lineThrough,
                        onTap: () => _set(() {
                          _defaultTextStrikethrough = !curStrike;
                          if (txtL != null) txtL.isStrikethrough = !curStrike;
                        }),
                      ),
                      typeOptBtn(
                        label: 'T̄',
                        tip: 'Overline',
                        active: curOver,
                        deco: TextDecoration.overline,
                        onTap: () => _set(() {
                          _defaultTextOverline = !curOver;
                          if (txtL != null) txtL.isOverline = !curOver;
                        }),
                      ),
                      typeOptBtn(
                        label: curRtl ? 'RTL' : 'LTR',
                        tip: 'Toggle Right-to-Left (Urdu / Arabic) vs Left-to-Right',
                        active: curRtl,
                        onTap: () => _set(() {
                          _defaultTextRtl = !curRtl;
                          if (txtL != null) txtL.isRtl = !curRtl;
                        }),
                      ),
                    ],
                  ),
                  const Divider(height: 12),

                  // PARAGRAPH ALIGNMENT (Left, Center, Right, Justify)
                  const Text(
                    'PARAGRAPH ALIGNMENT',
                    style: TextStyle(
                      fontSize: 9.6,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                      color: Colors.white60,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      alignBtn(TextAlign.left, Icons.format_align_left_rounded,
                          'Align Left'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.center,
                          Icons.format_align_center_rounded, 'Align Center'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.right,
                          Icons.format_align_right_rounded, 'Align Right'),
                      const SizedBox(width: 4),
                      alignBtn(TextAlign.justify,
                          Icons.format_align_justify_rounded, 'Justify'),
                    ],
                  ),
                ];
              }(), 

              // CROP TOOL CONTROLS (4-Side Crop + Aspect Locks)
              if (_activeTool == PsTool.crop) ...[
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final a in const ['free', '1:1', '4:5', '9:16', '16:9'])
                      InkWell(
                        onTap: () => _applyCropAspectPreset(a),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: _cropAspectLock == a
                                ? const Color(0xFF06B6D4).withAlpha(50)
                                : th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _cropAspectLock == a
                                  ? const Color(0xFF22D3EE)
                                  : th.border,
                            ),
                          ),
                          child: Text(a.toUpperCase(),
                              style: const TextStyle(
                                  fontSize: 9.5, fontWeight: FontWeight.bold)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                _miniSlider('Top', _cropTop, 0, 0.45,
                    (v) => _set(() => _cropTop = v),
                    suffix: '%'),
                _miniSlider('Bottom', _cropBottom, 0, 0.45,
                    (v) => _set(() => _cropBottom = v),
                    suffix: '%'),
                _miniSlider('Left', _cropLeft, 0, 0.45,
                    (v) => _set(() => _cropLeft = v),
                    suffix: '%'),
                _miniSlider('Right', _cropRight, 0, 0.45,
                    (v) => _set(() => _cropRight = v),
                    suffix: '%'),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _commitCropToCanvas,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        icon: const Icon(Icons.crop_rounded, size: 14),
                        label: const Text('Apply Crop',
                            style: TextStyle(
                                fontSize: 10, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () => _set(() {
                        _cropTop = _cropBottom = _cropLeft = _cropRight = 0.0;
                        _cropAspectLock = 'free';
                      }),
                      child: const Text('Reset', style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
              ],

              // MAGIC WAND SELECTION TOOL (W) CONTROLS
              if (_activeTool == PsTool.magicWand) ...[
                const Text(
                  'Click anywhere on canvas to select matching colors.',
                  style: TextStyle(fontSize: 9.8, color: _proTextMuted),
                ),
                const SizedBox(height: 5),
                _miniSlider('Tolerance', _wandTolerance.toDouble(), 1, 140,
                    (v) => _set(() => _wandTolerance = v.round())),
                StudioCompactToggle(
                  label: 'Contiguous (Connected Area Only)',
                  value: _wandContiguous,
                  onChanged: (v) => _set(() => _wandContiguous = v),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _wandResult == null
                            ? null
                            : () => _applyMagicWandAsMask(keepInside: true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _proAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        child: const Text('Keep Inside',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.w600)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _wandResult == null
                            ? null
                            : () => _applyMagicWandAsMask(keepInside: false),
                        child: const Text('Cut Out / Erase',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Clear Magic Wand Selection',
                      visualDensity: VisualDensity.compact,
                      onPressed: _wandResult == null
                          ? null
                          : () {
                              _set(() {
                                _disposeWandResult();
                                _selectionRect = null;
                                _selectionPath = null;
                                _selectionInverted = false;
                              });
                              _scheduleCanvasTick();
                            },
                      icon: const Icon(Icons.close_rounded, size: 15),
                    ),
                  ],
                ),
              ],

              // CLONE STAMP (S) & FULL HEALING / REMOVE / PATCH / CONTENT-AWARE MOVE CONTROLS (J)
              if (_activeTool == PsTool.cloneStamp ||
                  _isHealingGroupTool(_activeTool)) ...[
                if (_isHealingGroupTool(_activeTool)) ...[
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final ht in const [
                        (t: PsTool.spotHealing, lbl: 'Spot Heal'),
                        (t: PsTool.healingBrush, lbl: 'Healing Brush'),
                        (t: PsTool.removeTool, lbl: 'Remove'),
                        (t: PsTool.patchTool, lbl: 'Patch'),
                        (t: PsTool.contentAwareMove, lbl: 'CA Move'),
                      ])
                        ChoiceChip(
                          label: Text(ht.lbl, style: const TextStyle(fontSize: 9.2)),
                          selected: _activeTool == ht.t,
                          selectedColor: _proAccent,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _selectTool(ht.t),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  switch (_activeTool) {
                    PsTool.cloneStamp => _cloneSourceDocPt == null
                        ? 'Step 1: Hold Alt + Click canvas to pick source.\nStep 2: Paint anywhere to clone exact pixels!'
                        : 'Source set at (${_cloneSourceDocPt!.dx.round()}, ${_cloneSourceDocPt!.dy.round()}) — Paint to clone • Alt+Click to resample.',
                    PsTool.healingBrush => _cloneSourceDocPt == null
                        ? 'Step 1: Hold Alt + Click clean texture source.\nStep 2: Paint target — copies crisp texture & auto-blends lighting/color!'
                        : 'Texture Source at (${_cloneSourceDocPt!.dx.round()}, ${_cloneSourceDocPt!.dy.round()}) — Paint anywhere to blend seamlessly!',
                    PsTool.removeTool =>
                      'Brush over watermarks (like Pollinations logo), wires, or objects — removes with crisp matched surrounding texture!',
                    PsTool.patchTool => _patchPolyClosed
                        ? 'Loop ready! Drag INSIDE the loop onto a clean area to patch seamlessly (or click Content-Aware Fill below).'
                        : 'Step 1: Draw a loop around the watermark/object.\nStep 2: Drag inside the loop onto a clean area!',
                    PsTool.contentAwareMove => _patchPolyClosed
                        ? 'Loop ready! Drag INSIDE the loop to move the object — old hole fills automatically!'
                        : 'Step 1: Draw a loop around an object.\nStep 2: Drag it to a new position on canvas!',
                    _ =>
                      'Paint over blemishes, marks, or watermarks — uses real crisp texture matching (zero blur)!',
                  },
                  style: const TextStyle(fontSize: 9.5, color: _proTextMuted, height: 1.3),
                ),
                const SizedBox(height: 6),
                if (_activeTool != PsTool.patchTool &&
                    _activeTool != PsTool.contentAwareMove) ...[
                  _miniSlider('Brush Size', _brushSize.clamp(4.0, 400.0), 4, 400,
                      (v) => _setBrushSize(v),
                      suffix: 'px'),
                  if (_activeTool == PsTool.cloneStamp ||
                      _activeTool == PsTool.healingBrush)
                    _miniSlider('Hardness', _brushHardness, 0.0, 1.0,
                        (v) => _set(() => _brushHardness = v),
                        suffix: '%', recordUndo: false),
                  if (_activeTool == PsTool.cloneStamp)
                    _miniSlider('Opacity', _brushOpacity, 0.1, 1.0,
                        (v) => _set(() => _brushOpacity = v),
                        suffix: '%', recordUndo: false),
                ],
                if (_activeTool == PsTool.removeTool) ...[
                  const SizedBox(height: 4),
                  // Photoshop Remove Tool Mode Selector: Auto | Offline Fast | AI Generative
                  Row(
                    children: [
                      for (final em in const [
                        (id: 'auto', lbl: 'Auto (Best)'),
                        (id: 'offline', lbl: 'Offline Fast'),
                        (id: 'ai', lbl: 'AI Remove'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 3),
                            child: ChoiceChip(
                              label: Center(
                                  child: Text(em.lbl,
                                      style: const TextStyle(fontSize: 8.8))),
                              selected: _removeEngineMode == em.id,
                              selectedColor: const Color(0xFFEC4899),
                              visualDensity: VisualDensity.compact,
                              onSelected: (_) =>
                                  _set(() => _removeEngineMode = em.id),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: const Color(0xFFEC4899),
                    value: _removeAfterEachStroke,
                    onChanged: (v) =>
                        _set(() => _removeAfterEachStroke = v == true),
                    title: const Text(
                      'Remove after each stroke (OFF = multi-stroke + Enter)',
                      style: TextStyle(fontSize: 9.4, color: _proText),
                    ),
                  ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: const Color(0xFFEC4899),
                    value: _removeAutoCloseLoop,
                    onChanged: (v) =>
                        _set(() => _removeAutoCloseLoop = v == true),
                    title: const Text(
                      'Auto-fill closed loop (draw circle around object!)',
                      style: TextStyle(fontSize: 9.4, color: _proText),
                    ),
                  ),

                  if (_removeToolStrokes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed:
                                _isBusy ? null : _applyPendingRemoveToolStrokes,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFEC4899),
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 28),
                            ),
                            icon: const Icon(Icons.check_rounded, size: 14),
                            label: Text(
                              'Apply Remove (${_removeToolStrokes.length}) • Enter',
                              style: const TextStyle(fontSize: 9.8),
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        IconButton(
                          tooltip: 'Cancel Pink Strokes (Esc)',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _set(() => _removeToolStrokes.clear());
                            _scheduleCanvasTick();
                          },
                          icon: const Icon(Icons.close_rounded,
                              size: 16, color: _proDanger),
                        ),
                      ],
                    ),
                  ],
                ],
                // UNIVERSAL PHOTOSHOP SAMPLE MODE (Current Layer | Current & Below | All Layers + New Layer!)
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _proBgCanvas.withAlpha(180),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: _proBorderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.layers_outlined,
                              size: 12.5, color: _proAccentLight),
                          const SizedBox(width: 5),
                          const Text(
                            'SAMPLE:',
                            style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: _proTextMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Container(
                              height: 24,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                color: _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(color: _proBorder),
                              ),
                              child: DropdownButtonHideUnderline(
                                child: DropdownButton<String>(
                                  value: _retouchSampleMode,
                                  isDense: true,
                                  isExpanded: true,
                                  dropdownColor: _proBgPanel,
                                  icon: const Icon(
                                      Icons.arrow_drop_down_rounded,
                                      size: 16,
                                      color: _proTextMuted),
                                  style: const TextStyle(
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.w600,
                                    color: _proText,
                                  ),
                                  items: const [
                                    DropdownMenuItem(
                                      value: 'current',
                                      child: Text('Current Layer'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'current_below',
                                      child: Text('Current & Below'),
                                    ),
                                    DropdownMenuItem(
                                      value: 'all',
                                      child: Text('All Layers'),
                                    ),
                                  ],
                                  onChanged: (v) {
                                    if (v == null) return;
                                    _set(() {
                                      _retouchSampleMode = v;
                                      _statusText =
                                          'Sample Mode set to "${_retouchSampleModeLabel(v)}" (applies to Remove, Spot Healing, Healing Brush, Patch, Clone & Content-Aware!)';
                                    });
                                  },
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      CheckboxListTile(
                        dense: true,
                        visualDensity: const VisualDensity(vertical: -4),
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        activeColor: _proAccent,
                        value: _retouchOutputNewLayer,
                        onChanged: (v) =>
                            _set(() => _retouchOutputNewLayer = v == true),
                        title: const Text(
                          'Output to New Layer (Non-Destructive)',
                          style: TextStyle(fontSize: 9.2, color: _proTextMuted),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isHealingGroupTool(_activeTool)) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _isBusy ? null : _handleContentAwareFill,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF059669),
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 28),
                          ),
                          icon: const Icon(Icons.auto_fix_high_rounded, size: 13.5),
                          label: const Text('Content-Aware Fill (Shift+F5)',
                              style: TextStyle(fontSize: 9.8)),
                        ),
                      ),
                      if (_patchPolyPoints.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        IconButton(
                          tooltip: 'Clear Loop',
                          visualDensity: VisualDensity.compact,
                          onPressed: () {
                            _set(() {
                              _patchPolyPoints.clear();
                              _patchPolyClosed = false;
                              _patchDragOffsetDoc = Offset.zero;
                            });
                            _scheduleCanvasTick();
                          },
                          icon: const Icon(Icons.close_rounded, size: 15),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
              // PATH SELECTION (A) & DIRECT SELECTION (Shift+A) CONTROLS
              if (_activeTool == PsTool.pathSelect || _activeTool == PsTool.directSelect) ...[
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Path Select', style: TextStyle(fontSize: 9.6))),
                        selected: _activeTool == PsTool.pathSelect,
                        selectedColor: _proAccent,
                        onSelected: (_) => _selectTool(PsTool.pathSelect),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: ChoiceChip(
                        label: const Center(child: Text('Direct Anchor', style: TextStyle(fontSize: 9.6))),
                        selected: _activeTool == PsTool.directSelect,
                        selectedColor: _proAccent,
                        onSelected: (_) => _selectTool(PsTool.directSelect),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _activeTool == PsTool.directSelect
                      ? 'Click any Vector Shape or Pen Path to show its anchors, then drag individual anchor points!'
                      : 'Drag anywhere on an active Pen Path or Vector Shape to move the whole shape cleanly!',
                  style: const TextStyle(fontSize: 9.6, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _penNodes.length < 3
                            ? null
                            : () => _convertPenPathToSelection(inverse: false),
                        child: const Text('To Selection', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _penNodes.isEmpty ? null : _clearPenPath,
                        child: const Text('Done / Clear', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                  ],
                ),
              ],

              // LASSO FREEHAND / POLYGONAL / SELECTION BRUSH (L) CONTROLS
              if (_activeTool == PsTool.lasso) ...[
                Row(
                  children: [
                    for (final lm in const [
                      ('freehand', 'Freehand'),
                      ('polygonal', 'Polygonal'),
                      ('brush', 'Sel Brush'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 3),
                          child: InkWell(
                            onTap: () => _set(() {
                              _lassoMode = lm.$1;
                              _lassoPoints.clear();
                              _lassoClosed = false;
                            }),
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              height: 24,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _lassoMode == lm.$1 ? _proAccent : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: _lassoMode == lm.$1 ? _proAccentLight : _proBorder,
                                ),
                              ),
                              child: Text(
                                lm.$2,
                                style: TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: _lassoMode == lm.$1 ? FontWeight.w700 : FontWeight.w500,
                                  color: _lassoMode == lm.$1 ? Colors.white : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  _lassoMode == 'polygonal'
                      ? 'Click corners to draw straight selection edges — click starting point to close!'
                      : (_lassoMode == 'brush'
                          ? 'Paint directly on canvas to add/subtract dotted selection (Uses Brush Size)!'
                          : 'Drag freely on canvas around any subject to create a custom selection!'),
                  style: const TextStyle(fontSize: 9.6, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                _miniSlider('Feather', _brushFeather, 0, 40,
                    (v) => _set(() => _brushFeather = v),
                    suffix: 'px', recordUndo: false),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _lassoPoints.length < 3
                            ? null
                            : () => _applyLassoAsMask(keepInside: true),
                        child: const Text('Keep Inside',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _lassoPoints.length < 3
                            ? null
                            : () => _applyLassoAsMask(keepInside: false),
                        child: const Text('Cut Out',
                            style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    OutlinedButton(
                      onPressed: _lassoPoints.length < 3
                          ? null
                          : _convertLassoToShape,
                      child: const Text('Shape',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ],
                ),
              ],

              // PAINT BUCKET FLOOD FILL TOOL (K) CONTROLS
              if (_activeTool == PsTool.paintBucket) ...[
                const Text(
                  'Click anywhere on canvas to flood-fill matching pixels with Foreground Color.',
                  style: TextStyle(fontSize: 9.8, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                StudioColorSwatchButton(
                  label: 'Fill Color',
                  color: _activeColor,
                  onColorPicked: (c) => _set(() => _activeColor = c),
                ),
                const SizedBox(height: 4),
                _miniSlider('Tolerance', _bucketTolerance.toDouble(), 1, 160,
                    (v) => _set(() => _bucketTolerance = v.round()),
                    recordUndo: false),
                _miniSlider('Opacity', _brushOpacity, 0.1, 1.0,
                    (v) => _set(() => _brushOpacity = v),
                    suffix: '%', recordUndo: false),
                StudioCompactToggle(
                  label: 'Contiguous (Connected Area Only)',
                  value: _bucketContiguous,
                  onChanged: (v) => _set(() => _bucketContiguous = v),
                ),
              ],

              // BLUR / SHARPEN (R), DODGE (O), BURN (Shift+O), SPONGE (Shift+S), SMUDGE (N) CONTROLS
              if (_isExtraPixelBrushTool) ...[
                if (_activeTool == PsTool.liquify) ...[
                  const Text(
                    'LIQUIFY WARP MODE',
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: FontWeight.w700,
                      color: _proTextMuted,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      for (final lm in const [
                        ('push', 'Push'),
                        ('pinch', 'Pinch'),
                        ('bloat', 'Bloat'),
                        ('twirl', 'Twirl'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 3),
                            child: InkWell(
                              onTap: () => _set(() => _liquifyMode = lm.$1),
                              borderRadius: BorderRadius.circular(4),
                              child: Container(
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _liquifyMode == lm.$1
                                      ? _proAccent
                                      : _proBgControl,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(
                                    color: _liquifyMode == lm.$1
                                        ? _proAccentLight
                                        : _proBorder,
                                  ),
                                ),
                                child: Text(
                                  lm.$2,
                                  style: TextStyle(
                                    fontSize: 9.3,
                                    fontWeight: _liquifyMode == lm.$1
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: _liquifyMode == lm.$1
                                        ? Colors.white
                                        : _proTextMuted,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                if (_activeTool == PsTool.blurBrush)
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Blur Brush',
                                  style: TextStyle(fontSize: 9.8))),
                          selected: !_blurBrushIsSharpen,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              _set(() => _blurBrushIsSharpen = false),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Sharpen Brush',
                                  style: TextStyle(fontSize: 9.8))),
                          selected: _blurBrushIsSharpen,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              _set(() => _blurBrushIsSharpen = true),
                        ),
                      ),
                    ],
                  ),
                if (_activeTool == PsTool.sponge)
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Saturate (Pop)',
                                  style: TextStyle(fontSize: 9.6))),
                          selected: _spongeSaturate,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              _set(() => _spongeSaturate = true),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: ChoiceChip(
                          label: const Center(
                              child: Text('Desaturate (B&W)',
                                  style: TextStyle(fontSize: 9.6))),
                          selected: !_spongeSaturate,
                          selectedColor: _proAccent,
                          onSelected: (_) =>
                              _set(() => _spongeSaturate = false),
                        ),
                      ),
                    ],
                  ),
                if (_activeTool == PsTool.dodge || _activeTool == PsTool.burn) ...[
                  Row(
                    children: [
                      for (final rg in const [
                        ('shadows', 'Shadows'),
                        ('midtones', 'Midtones'),
                        ('highlights', 'Highlights'),
                      ])
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: ChoiceChip(
                              label: Center(
                                  child: Text(rg.$2,
                                      style: const TextStyle(fontSize: 8.8))),
                              selected: _dodgeBurnRange == rg.$1,
                              selectedColor: _proAccent,
                              onSelected: (_) =>
                                  _set(() => _dodgeBurnRange = rg.$1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                _miniSlider('Brush Size', _brushSize.clamp(6.0, 400.0), 6, 400,
                    (v) => _setBrushSize(v),
                    suffix: 'px', recordUndo: false),
                _miniSlider(
                    (_activeTool == PsTool.dodge || _activeTool == PsTool.burn)
                        ? 'Exposure'
                        : 'Strength',
                    _pixelBrushStrength,
                    0.08,
                    1.0,
                    (v) => _set(() => _pixelBrushStrength = v),
                    suffix: '%',
                    recordUndo: false),
              ],

              // FRAME / CLIPPING PLACEHOLDER TOOL (F) CONTROLS
              if (_activeTool == PsTool.frame) ...[
                const Text(
                  'Drag on canvas to create a Photo Frame, then click Place Photo to auto-clip any image inside!',
                  style: TextStyle(fontSize: 9.6, color: _proTextMuted),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final fk in const [
                      'circle',
                      'rounded',
                      'rect',
                      'arch',
                      'hexagon',
                      'star',
                      'heart',
                      'shield',
                    ])
                      InkWell(
                        onTap: () => _set(() => _frameShapeKind = fk),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 34,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _frameShapeKind == fk
                                ? _proAccent.withAlpha(55)
                                : _proBgHeader,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: _frameShapeKind == fk
                                  ? _proAccentLight
                                  : _proBorder,
                            ),
                          ),
                          child: PsCustomShapeThumb(
                            shapeKind: fk,
                            size: 18,
                            color: _frameShapeKind == fk
                                ? Colors.white
                                : _proTextMuted,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                ElevatedButton.icon(
                  onPressed: (sel != null && sel.type == 'shape')
                      ? () => _placePhotoIntoSelectedFrame(sel)
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _proAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 28),
                  ),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                  label: const Text('Place Photo from PC',
                      style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 5),
                OutlinedButton.icon(
                  onPressed: (sel != null &&
                          sel.type == 'shape' &&
                          _layers.any((l) =>
                              l.type == 'image' && l.decodedImage != null))
                      ? () => _clipExistingImageIntoFrame(sel)
                      : null,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _proBorder),
                    foregroundColor: _proText,
                    minimumSize: const Size(0, 27),
                  ),
                  icon: const Icon(Icons.layers_outlined, size: 13.5),
                  label: const Text('Place Canvas Image Inside Frame',
                      style: TextStyle(fontSize: 9.5)),
                ),
              ],

              // RULER / MEASURE & HORIZON STRAIGHTEN TOOL (Shift+I) CONTROLS
              if (_activeTool == PsTool.measure) ...[
                Builder(
                  builder: (_) {
                    final hasM =
                        _measureStartDoc != null && _measureEndDoc != null;
                    final d = hasM
                        ? (_measureEndDoc! - _measureStartDoc!)
                        : Offset.zero;
                    final ang = hasM
                        ? (math.atan2(d.dy, d.dx) * 180.0 / math.pi)
                        : 0.0;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: _proBgHeader,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(color: _proBorder),
                          ),
                          child: Text(
                            hasM
                                ? 'Distance: ${d.distance.toStringAsFixed(1)} px\nΔX: ${d.dx.round()} px   •   ΔY: ${d.dy.round()} px\nAngle: ${ang.toStringAsFixed(2)}°'
                                : 'Drag between any 2 points on canvas to measure distance (px) & angle (°).',
                            style: const TextStyle(
                              fontSize: 10.0,
                              fontFamily: 'Consolas',
                              color: _proText,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed:
                                    hasM ? _straightenLayerFromMeasure : null,
                                icon: const Icon(
                                    Icons.rotate_90_degrees_ccw_rounded,
                                    size: 14),
                                label: const Text('Straighten Layer',
                                    style: TextStyle(fontSize: 9.8)),
                              ),
                            ),
                            const SizedBox(width: 5),
                            OutlinedButton(
                              onPressed: hasM
                                  ? () {
                                      _set(() {
                                        _measureStartDoc = null;
                                        _measureEndDoc = null;
                                      });
                                      _scheduleCanvasTick();
                                    }
                                  : null,
                              child: const Text('Clear',
                                  style: TextStyle(fontSize: 9.8)),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ],


              // NON-DESTRUCTIVE ADJUSTMENT LAYER LIVE CONTROLS
              if (sel != null && sel.type == 'adjustment') ...[
                Container(
                  padding: const EdgeInsets.all(7),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: _proBgHeader,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: _proBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.contrast_rounded,
                              size: 13.5, color: _proAccentLight),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              'ADJUSTMENT • ${sel.name.toUpperCase()}',
                              style: const TextStyle(
                                  fontSize: 9.8,
                                  fontWeight: FontWeight.w700,
                                  color: _proText),
                            ),
                          ),
                          InkWell(
                            onTap: () => _toggleClippingMask(sel),
                            child: Text(
                              sel.clippedToBelow ? 'Clipped ✓' : 'Clip Below',
                              style: const TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.w600,
                                  color: _proAccentLight),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      if (sel.adjKind == 'brightness_contrast') ...[
                        _miniSlider('Brightness', sel.adjBrightness, -0.8, 0.8,
                            (v) {
                          _set(() => sel.adjBrightness = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Contrast', sel.adjContrast, -0.7, 1.2, (v) {
                          _set(() => sel.adjContrast = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'hue_saturation') ...[
                        _miniSlider('Hue', sel.adjHue, -180, 180, (v) {
                          _set(() => sel.adjHue = v);
                          _scheduleCanvasTick();
                        }, suffix: '°'),
                        _miniSlider('Saturation', sel.adjSaturation, -1.0, 1.2,
                            (v) {
                          _set(() => sel.adjSaturation = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Lightness', sel.adjLightness, -0.7, 0.7,
                            (v) {
                          _set(() => sel.adjLightness = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'color_balance') ...[
                        _miniSlider('Cyan / Red', sel.adjRed, -1.0, 1.0, (v) {
                          _set(() => sel.adjRed = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Mag / Green', sel.adjGreen, -1.0, 1.0, (v) {
                          _set(() => sel.adjGreen = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Yel / Blue', sel.adjBlue, -1.0, 1.0, (v) {
                          _set(() => sel.adjBlue = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'curves_levels') ...[
                        _miniSlider('Blacks', sel.adjBlack, 0.0, 0.45, (v) {
                          _set(() => sel.adjBlack = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Whites', sel.adjWhite, 0.55, 1.0, (v) {
                          _set(() => sel.adjWhite = v);
                          _scheduleCanvasTick();
                        }),
                        _miniSlider('Midtones', sel.adjGamma, -0.5, 0.5, (v) {
                          _set(() => sel.adjGamma = v);
                          _scheduleCanvasTick();
                        }),
                      ] else if (sel.adjKind == 'solid_color') ...[
                        StudioColorSwatchButton(
                          label: 'Solid Fill Color',
                          color: sel.adjColor,
                          onColorPicked: (c) {
                            _set(() => sel.adjColor = c);
                            _scheduleCanvasTick();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],

              // SMART OBJECT QUICK BAR
              if (sel != null && sel.type == 'smart_object') ...[
                Container(
                  padding: const EdgeInsets.all(7),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: _proBgHeader,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: _proAccent.withAlpha(120)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.inventory_2_outlined,
                          size: 14, color: _proAccentLight),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Smart Object (${sel.smartChildren.length} embedded layers)',
                          style:
                              const TextStyle(fontSize: 9.8, color: _proText),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: () => _unpackSmartObject(sel),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 24),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        child: const Text('Unpack / Edit',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                    ],
                  ),
                ),
              ],

              // ZOOM TOOL CONTROLS (Click = Zoom In, Shift+Click = Zoom Out)
              if (_activeTool == PsTool.zoom) ...[
                const Text(
                  'Click canvas = Zoom In  •  Shift + Click (or Right-Click) = Zoom Out',
                  style: TextStyle(fontSize: 9.8, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _set(
                            () => _zoom = (_zoom * 1.28).clamp(0.10, 8.0)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF06B6D4),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 6),
                        ),
                        icon: const Icon(Icons.zoom_in_rounded, size: 14),
                        label: const Text('Zoom In',
                            style: TextStyle(
                                fontSize: 9.8, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _set(
                            () => _zoom = (_zoom / 1.28).clamp(0.10, 8.0)),
                        icon: const Icon(Icons.zoom_out_rounded, size: 14),
                        label: const Text('Zoom Out',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _fitCanvasToViewport,
                        child: const Text('Fit Screen',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _set(() {
                          _zoom = 1.0;
                          _panOffset = Offset.zero;
                        }),
                        child: const Text('100% Actual',
                            style: TextStyle(fontSize: 9.8)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. ALIGN & DISTRIBUTE + PERSPECTIVE + LAYER STYLES (fx) BAR
        if (sel != null) ...[
          Container(
            padding: const EdgeInsets.all(8),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _proBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text(
                      'ALIGN TO:',
                      style: TextStyle(
                          fontSize: 9.2,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.5,
                          color: _proTextMuted),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      height: 21,
                      padding: const EdgeInsets.all(1.5),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final opt in const [
                            ('selection', 'Layers', 'Align selected layers relative to each other'),
                            ('canvas', 'Canvas', 'Align selected layer(s) relative to full Canvas'),
                          ])
                            Tooltip(
                              message: opt.$3,
                              child: InkWell(
                                onTap: () => _set(() {
                                  _alignTargetMode = opt.$1;
                                  _statusText = opt.$1 == 'canvas'
                                      ? 'Align To: Full Canvas'
                                      : 'Align To: Selected Layers';
                                }),
                                borderRadius: BorderRadius.circular(3),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _alignTargetMode == opt.$1
                                        ? _proAccent
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                  child: Text(
                                    opt.$2,
                                    style: TextStyle(
                                      fontSize: 9.2,
                                      fontWeight: FontWeight.w600,
                                      color: _alignTargetMode == opt.$1
                                          ? Colors.white
                                          : _proTextMuted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _selectedLayerIds.length > 1
                          ? '${_selectedLayerIds.length} sel'
                          : '1 sel',
                      style: const TextStyle(
                        fontSize: 8.8,
                        fontFamily: 'Consolas',
                        color: _proTextDim,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final al in const [
                      ('left', Icons.align_horizontal_left_rounded, 'Align Left'),
                      ('center_h', Icons.align_horizontal_center_rounded, 'Align Center H'),
                      ('right', Icons.align_horizontal_right_rounded, 'Align Right'),
                      ('top', Icons.align_vertical_top_rounded, 'Align Top'),
                      ('center_v', Icons.align_vertical_center_rounded, 'Align Middle V'),
                      ('bottom', Icons.align_vertical_bottom_rounded, 'Align Bottom'),
                      ('dist_h', Icons.horizontal_distribute_rounded, 'Distribute Horizontal (3+ Layers)'),
                      ('dist_v', Icons.vertical_distribute_rounded, 'Distribute Vertical (3+ Layers)'),
                    ])
                      Tooltip(
                        message: al.$3,
                        child: InkWell(
                          onTap: () => _alignSelectedLayers(al.$1),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            width: 28,
                            height: 25,
                            decoration: BoxDecoration(
                              color: _proBgControl,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: _proBorderSubtle),
                            ),
                            child: Icon(al.$2, size: 13.5, color: _proText),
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
                        onPressed: () => _togglePerspectiveMode(sel),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: _perspectiveEditMode
                              ? _proAccent.withAlpha(48)
                              : Colors.transparent,
                          side: BorderSide(
                            color: _perspectiveEditMode
                                ? _proAccent
                                : _proBorder,
                          ),
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: Icon(Icons.transform_rounded,
                            size: 13,
                            color: _perspectiveEditMode
                                ? _proAccentLight
                                : _proTextMuted),
                        label: Text(
                          _perspectiveEditMode ? 'Distort ON' : 'Perspective',
                          style: const TextStyle(
                              fontSize: 9.5, color: _proText),
                        ),
                      ),
                    ),
                    if (sel.perspectiveCorners != null) ...[
                      const SizedBox(width: 4),
                      Tooltip(
                        message: 'Reset Perspective Corners',
                        child: OutlinedButton(
                          onPressed: () {
                            _pushUndo('Reset Perspective');
                            _set(() {
                              sel.perspectiveCorners = null;
                              _perspectiveEditMode = false;
                            });
                            _scheduleCanvasTick();
                          },
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(26, 26),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          child: const Icon(Icons.restart_alt_rounded,
                              size: 13, color: _proTextMuted),
                        ),
                      ),
                    ],
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _showLayerStylesFxDialog(sel),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: sel.hasAnyFx
                              ? _proAccent.withAlpha(42)
                              : Colors.transparent,
                          side: BorderSide(
                            color: sel.hasAnyFx ? _proAccent : _proBorder,
                          ),
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        icon: const Text('fx',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontStyle: FontStyle.italic,
                                fontWeight: FontWeight.w800,
                                color: _proAccentLight)),
                        label: const Text('Layer Styles',
                            style:
                                TextStyle(fontSize: 9.5, color: _proText)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // 2A-1. PHOTO FRAME PLACEHOLDER QUICK CARD (Always visible whenever a Frame layer is selected!)
        if (_isFrameLayer(sel))
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: _proAccent.withAlpha(140)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.crop_free_rounded,
                        size: 13.5, color: _proAccentLight),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        'PHOTO FRAME (${sel!.name})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10.0,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: _proText,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                const Text(
                  'Place a photo from PC or clip an existing canvas image inside this frame (or Double-Click frame on canvas!):',
                  style: TextStyle(fontSize: 9.0, color: _proTextMuted, height: 1.3),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: () => _placePhotoIntoSelectedFrame(sel),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _proAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 28),
                  ),
                  icon: const Icon(Icons.add_photo_alternate_outlined, size: 14),
                  label: const Text('Place Photo from PC',
                      style: TextStyle(fontSize: 9.8, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 5),
                OutlinedButton.icon(
                  onPressed: _layers.any(
                          (l) => l.type == 'image' && l.decodedImage != null)
                      ? () => _clipExistingImageIntoFrame(sel)
                      : null,
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: _proBorder),
                    foregroundColor: _proText,
                    minimumSize: const Size(0, 27),
                  ),
                  icon: const Icon(Icons.layers_outlined, size: 13.5),
                  label: const Text('Use Existing Canvas Image',
                      style: TextStyle(fontSize: 9.5)),
                ),
              ],
            ),
          ),

        // 2A-2. INSTANT ICON / LAYER COLOR & QUICK FX CARD (Recolor Icons & PNGs anytime in 1 click!)
        if (sel != null && (sel.type == 'image' || sel.type == 'smart_object'))
          Builder(
            builder: (_) {
              final isIconLayer = sel.name.startsWith('Icon:') || sel.id.startsWith('ico_');
              final multiTargets = _selectedLayerIds.length > 1
                  ? _layers
                      .where((x) =>
                          _selectedLayerIds.contains(x.id) &&
                          (x.type == 'image' || x.type == 'smart_object') &&
                          !x.locked)
                      .toList()
                  : [sel];
              final activeSwatchCol = sel.fxColorOverlayColor;

              void applyColorToTargets(Color c) {
                _pushUndo(multiTargets.length > 1
                    ? 'Change Color (${multiTargets.length} Layers)'
                    : 'Change "${sel.name}" Color');
                _set(() {
                  for (final t in multiTargets) {
                    t.fxColorOverlayEnabled = true;
                    t.fxColorOverlayColor = c;
                    t.fxColorOverlayOpacity = 1.0;
                    t.fxColorOverlayBlendMode = 'normal';
                  }
                  _statusText = multiTargets.length > 1
                      ? 'Changed color of ${multiTargets.length} selected layers to ${ColorUtils.toHex(c)}!'
                      : 'Changed "${sel.name}" color to ${ColorUtils.toHex(c)}!';
                });
                _scheduleCanvasTick();
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _proBgCard,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isIconLayer
                        ? _proAccent.withAlpha(115)
                        : _proBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          isIconLayer
                              ? Icons.palette_rounded
                              : Icons.color_lens_outlined,
                          size: 13.5,
                          color: _proAccentLight,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            isIconLayer
                                ? (multiTargets.length > 1
                                    ? 'ICON COLOR (${multiTargets.length} SEL)'
                                    : 'ICON COLOR & EFFECTS')
                                : (multiTargets.length > 1
                                    ? 'LAYER COLOR OVERLAY (${multiTargets.length})'
                                    : 'LAYER COLOR & QUICK FX'),
                            style: const TextStyle(
                              fontSize: 10.0,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                              color: _proText,
                            ),
                          ),
                        ),
                        if (sel.fxColorOverlayEnabled)
                          Tooltip(
                            message: 'Reset to Original Color',
                            child: InkWell(
                              onTap: () {
                                _pushUndo('Reset Layer Color');
                                _set(() {
                                  for (final t in multiTargets) {
                                    t.fxColorOverlayEnabled = false;
                                  }
                                  _statusText = 'Restored original color.';
                                });
                                _scheduleCanvasTick();
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 2),
                                child: Text(
                                  'Reset',
                                  style: TextStyle(
                                    fontSize: 9.2,
                                    color: _proDanger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    StudioColorSwatchButton(
                      label: sel.fxColorOverlayEnabled
                          ? 'Active Color (${ColorUtils.toHex(activeSwatchCol)})'
                          : (isIconLayer ? 'Change Icon Color' : 'Tint / Color Overlay'),
                      color: activeSwatchCol,
                      onColorPicked: applyColorToTargets,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final sw in const [
                          Color(0xFFFFFFFF),
                          Color(0xFF000000),
                          Color(0xFFFACC15),
                          Color(0xFF22D3EE),
                          Color(0xFF3B82F6),
                          Color(0xFF22C55E),
                          Color(0xFFEF4444),
                          Color(0xFFF97316),
                          Color(0xFFEC4899),
                          Color(0xFFA855F7),
                        ])
                          InkWell(
                            onTap: () => applyColorToTargets(sw),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 19,
                              height: 19,
                              decoration: BoxDecoration(
                                color: sw,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: (sel.fxColorOverlayEnabled &&
                                          activeSwatchCol.value == sw.value)
                                      ? _proAccentLight
                                      : Colors.white30,
                                  width: (sel.fxColorOverlayEnabled &&
                                          activeSwatchCol.value == sw.value)
                                      ? 2.2
                                      : 1.0,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (final qfx in [
                          (
                            lbl: 'Glow',
                            on: sel.fxOuterGlowEnabled,
                            tap: () {
                              _pushUndo('Toggle Outer Glow');
                              _set(() {
                                final nv = !sel.fxOuterGlowEnabled;
                                for (final t in multiTargets) {
                                  t.fxOuterGlowEnabled = nv;
                                }
                              });
                              _scheduleCanvasTick();
                            },
                          ),
                          (
                            lbl: 'Shadow',
                            on: sel.dropShadowEnabled,
                            tap: () {
                              _pushUndo('Toggle Drop Shadow');
                              _set(() {
                                final nv = !sel.dropShadowEnabled;
                                for (final t in multiTargets) {
                                  t.dropShadowEnabled = nv;
                                }
                              });
                              _scheduleCanvasTick();
                            },
                          ),
                          (
                            lbl: 'Stroke',
                            on: sel.fxStrokeEnabled,
                            tap: () {
                              _pushUndo('Toggle Stroke');
                              _set(() {
                                final nv = !sel.fxStrokeEnabled;
                                for (final t in multiTargets) {
                                  t.fxStrokeEnabled = nv;
                                }
                              });
                              _scheduleCanvasTick();
                            },
                          ),
                          (
                            lbl: 'Bevel',
                            on: sel.fxBevelEnabled,
                            tap: () {
                              _pushUndo('Toggle Bevel');
                              _set(() {
                                final nv = !sel.fxBevelEnabled;
                                for (final t in multiTargets) {
                                  t.fxBevelEnabled = nv;
                                }
                              });
                              _scheduleCanvasTick();
                            },
                          ),
                        ])
                          InkWell(
                            onTap: qfx.tap,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6.5, vertical: 3),
                              decoration: BoxDecoration(
                                color: qfx.on
                                    ? _proAccent.withAlpha(55)
                                    : _proBgControl,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: qfx.on ? _proAccent : _proBorderSubtle,
                                ),
                              ),
                              child: Text(
                                qfx.lbl,
                                style: TextStyle(
                                  fontSize: 9.0,
                                  fontWeight:
                                      qfx.on ? FontWeight.w700 : FontWeight.w500,
                                  color: qfx.on ? Colors.white : _proTextMuted,
                                ),
                              ),
                            ),
                          ),
                        InkWell(
                          onTap: () => _showLayerStylesFxDialog(sel),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6.5, vertical: 3),
                            decoration: BoxDecoration(
                              color: _proBgHeader,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: _proAccent.withAlpha(130)),
                            ),
                            child: const Text(
                              'fx All Styles…',
                              style: TextStyle(
                                fontSize: 9.0,
                                fontWeight: FontWeight.w700,
                                color: _proAccentLight,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),

        // 2B. QUICK TRANSFORM STRIP (Flip H/V, Rotate ±90°, Scale, Fit/Fill, Reset)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: th.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('TRANSFORM',
                        style: TextStyle(
                            fontSize: 10.2,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: Color(0xFF67E8F9))),
                    const Spacer(),
                    Text(
                      'X:${sel.x.round()} Y:${sel.y.round()} • ${(sel.width * sel.scale).round()}×${(sel.height * sel.scale).round()}px',
                      style: const TextStyle(
                        fontSize: 9.2,
                        fontFamily: 'Consolas',
                        color: Colors.white54,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Flip Horizontal');
                          _set(() => sel.flipH = !sel.flipH);
                          _recordActionStep('layer_flip', 'Flip Horizontal', {'horizontal': true});
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Flip H', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Flip Vertical');
                          _set(() => sel.flipV = !sel.flipV);
                          _recordActionStep('layer_flip', 'Flip Vertical', {'horizontal': false});
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Flip V', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo('Rotate +90°');
                          _set(() => _setLayerRotationAroundAnchor(
                              sel, sel.rotationDeg + 90));
                          _scheduleCanvasTick();
                          _recordActionStep('layer_rotate90', 'Rotate +90°');
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('+90°', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          _set(() {
                            sel.x = _docWidth / 2.0;
                            sel.y = _docHeight / 2.0;
                            sel.scale = 1.0;
                            sel.rotationDeg = 0.0;
                            sel.flipH = false;
                            sel.flipV = false;
                            sel.anchorX = 0.0;
                            sel.anchorY = 0.0;
                            sel.perspectiveCorners = null;
                            _perspectiveEditMode = false;
                          });
                          _scheduleCanvasTick();
                        },
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            minimumSize: const Size(0, 26)),
                        child: const Text('Reset', style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // Photoshop Reference / Anchor Point (9-Point Grid + Show ⊕ + Reset Center)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                  decoration: BoxDecoration(
                    color: _proBgHeader,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: _proBorderSubtle),
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'ANCHOR',
                        style: TextStyle(
                          fontSize: 9.0,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: _proTextMuted,
                        ),
                      ),
                      const SizedBox(width: 7),
                      _buildAnchorPoint9GridWidget(sel, compact: false),
                      const Spacer(),
                      if (sel.anchorX.abs() > 0.005 || sel.anchorY.abs() > 0.005)
                        InkWell(
                          onTap: () => _setLayerAnchorNormalized(sel, 0.0, 0.0),
                          borderRadius: BorderRadius.circular(4),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                            child: Text(
                              'Center',
                              style: TextStyle(
                                fontSize: 9.2,
                                fontWeight: FontWeight.w600,
                                color: _proAccentLight,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 5),
                _miniSlider('Scale', sel.scale, 0.10, 4.0, (v) {
                  _set(() => _setLayerScaleAroundAnchor(sel, v));
                  _scheduleCanvasTick();
                }, suffix: '%'),
                _miniSlider('Rotate', sel.rotationDeg, -180, 180, (v) {
                  _set(() => _setLayerRotationAroundAnchor(sel, v));
                  _scheduleCanvasTick();
                }, suffix: '°'),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _fitOrFillSelectedLayer(fill: false),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25)),
                        child: const Text('Fit Canvas', style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _fitOrFillSelectedLayer(fill: true),
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25)),
                        child: const Text('Fill Canvas', style: TextStyle(fontSize: 9.6)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // 2B. 1-CLICK AI BACKGROUND REMOVAL & LAYER MASK
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_fix_high_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  SizedBox(width: 5),
                  Text(
                    'IMAGE CUTOUT & MASK',
                    style: TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: _proText,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isBusy || imgTarget == null)
                    ? null
                    : _handleRemoveBackgroundOnSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: Text(
                  imgTarget == null
                      ? '1-Click Remove Background (Open Image)'
                      : '1-Click Remove Background',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: maskTarget == null
                          ? null
                          : () => _addOrToggleLayerMask(inverted: false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFBBF24),
                        side: BorderSide(
                            color: const Color(0xFFF59E0B).withAlpha(150)),
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.masks_rounded, size: 13.5),
                      label: Text(
                        maskTarget?.hasMask == true
                            ? 'Refine Mask (B)'
                            : '+ Add Mask',
                        style: const TextStyle(
                            fontSize: 9.8, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: (maskTarget == null || !maskTarget.hasMask)
                          ? null
                          : () {
                              _pushUndo('Invert Mask');
                              _set(() {
                                maskTarget.maskInverted = !maskTarget.maskInverted;
                                maskTarget.invalidateMaskCache();
                              });
                              _recordActionStep('invert_mask', 'Invert Mask');
                            },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      child: const Text('Invert Mask',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              if (maskTarget != null && maskTarget.hasMask) ...[
                const SizedBox(height: 5),
                _miniSlider(
                  'Feather',
                  maskTarget.maskFeather,
                  0,
                  30,
                  (v) => _set(() => maskTarget.maskFeather = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2B-PRO. LIVE NON-DESTRUCTIVE SMART FILTERS (Gaussian Blur, Motion Blur, Smart Sharpen!)
        if (sel != null && sel.type != 'group' && sel.type != 'adjustment') ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _proBgCard,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: sel.hasAnySmartFilter
                    ? const Color(0xFF22D3EE).withAlpha(150)
                    : th.border,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.blur_circular_rounded,
                        size: 13.5, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text(
                        'LIVE SMART FILTERS',
                        style: TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: _proText,
                        ),
                      ),
                    ),
                    if (sel.hasAnySmartFilter)
                      InkWell(
                        onTap: () {
                          _pushUndo('Reset Smart Filters');
                          _set(() {
                            sel.clearSmartFilters();
                            _statusText =
                                'Cleared Live Smart Filters on "${sel.name}"';
                          });
                          _scheduleCanvasTick();
                        },
                        borderRadius: BorderRadius.circular(4),
                        child: const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          child: Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 9.2,
                              color: _proDanger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: sel.smartBlurEnabled,
                        activeColor: _proAccent,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (v) {
                          _pushUndo('Toggle Smart Blur');
                          _set(() => sel.smartBlurEnabled = v == true);
                          _scheduleCanvasTick();
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text('Gaussian Blur (Live)',
                          style: TextStyle(fontSize: 10.2, color: _proText)),
                    ),
                    Text(
                      '${sel.smartBlurSigma.toStringAsFixed(1)}px',
                      style: const TextStyle(
                          fontSize: 9.4,
                          fontFamily: 'Consolas',
                          color: _proTextMuted),
                    ),
                  ],
                ),
                if (sel.smartBlurEnabled)
                  _miniSlider(
                    'Blur Radius',
                    sel.smartBlurSigma,
                    0.0,
                    40.0,
                    (v) {
                      _set(() => sel.smartBlurSigma = v);
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: sel.smartMotionBlurEnabled,
                        activeColor: _proAccent,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (v) {
                          _pushUndo('Toggle Smart Motion Blur');
                          _set(() => sel.smartMotionBlurEnabled = v == true);
                          _scheduleCanvasTick();
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text('Motion Blur (Directional)',
                          style: TextStyle(fontSize: 10.2, color: _proText)),
                    ),
                    Text(
                      '${sel.smartMotionBlurRadius.round()}px • ${sel.smartMotionBlurAngleDeg.round()}°',
                      style: const TextStyle(
                          fontSize: 9.4,
                          fontFamily: 'Consolas',
                          color: _proTextMuted),
                    ),
                  ],
                ),
                if (sel.smartMotionBlurEnabled) ...[
                  _miniSlider(
                    'Distance',
                    sel.smartMotionBlurRadius,
                    0.0,
                    32.0,
                    (v) {
                      _set(() => sel.smartMotionBlurRadius = v);
                      _scheduleCanvasTick();
                    },
                    suffix: 'px',
                  ),
                  _miniSlider(
                    'Angle',
                    sel.smartMotionBlurAngleDeg,
                    0.0,
                    360.0,
                    (v) {
                      _set(() => sel.smartMotionBlurAngleDeg = v);
                      _scheduleCanvasTick();
                    },
                    suffix: '°',
                  ),
                ],
                Row(
                  children: [
                    SizedBox(
                      width: 20,
                      height: 20,
                      child: Checkbox(
                        value: sel.smartSharpenEnabled,
                        activeColor: _proAccent,
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: (v) {
                          _pushUndo('Toggle Smart Sharpen');
                          _set(() => sel.smartSharpenEnabled = v == true);
                          _scheduleCanvasTick();
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    const Expanded(
                      child: Text('Smart Sharpen / Clarity',
                          style: TextStyle(fontSize: 10.2, color: _proText)),
                    ),
                    Text(
                      '${(sel.smartSharpenAmount * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 9.4,
                          fontFamily: 'Consolas',
                          color: _proTextMuted),
                    ),
                  ],
                ),
                if (sel.smartSharpenEnabled)
                  _miniSlider(
                    'Strength',
                    sel.smartSharpenAmount,
                    0.0,
                    1.0,
                    (v) {
                      _set(() => sel.smartSharpenAmount = v);
                      _scheduleCanvasTick();
                    },
                    suffix: '%',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],

        // 2C. RULERS & GUIDES (Photoshop Controls: Show Rulers, Show Guides, Lock, Snap, + Add Guide)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.straighten_rounded,
                      size: 13.5, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'RULERS & GUIDES',
                      style: TextStyle(
                        fontSize: 10.2,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: _proText,
                      ),
                    ),
                  ),
                  if (_hGuides.isNotEmpty || _vGuides.isNotEmpty)
                    InkWell(
                      onTap: () => _set(() {
                        _hGuides.clear();
                        _vGuides.clear();
                        _statusText = 'Cleared all guides.';
                      }),
                      child: const Text(
                        'Clear',
                        style: TextStyle(fontSize: 9.5, color: Colors.redAccent),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Rulers (Ctrl+R)',
                      value: _showRulers,
                      onChanged: (v) => _set(() => _showRulers = v),
                    ),
                  ),
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Guides (Ctrl+;)',
                      value: _showGuides,
                      onChanged: (v) => _set(() => _showGuides = v),
                    ),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Lock Guides',
                      value: _lockGuides,
                      activeColor: const Color(0xFFF59E0B),
                      onChanged: (v) => _set(() => _lockGuides = v),
                    ),
                  ),
                  Expanded(
                    child: StudioCompactToggle(
                      label: 'Snap to Guides',
                      value: _snapToGuides,
                      activeColor: const Color(0xFF10B981),
                      onChanged: (v) => _set(() => _snapToGuides = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _showAddNewGuideDialog,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 13),
                      label: const Text('Add Guide',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _addCenterCrosshairGuides,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 26),
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                      ),
                      icon: const Icon(Icons.center_focus_strong_rounded,
                          size: 12.5),
                      label: const Text('50% Center',
                          style: TextStyle(fontSize: 9.6)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. SMART CANVAS FILL & CUSTOM RESOLUTION
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Canvas Background & Size',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 5),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final m in const [
                    ('transparent', 'Alpha'),
                    ('blur', 'Blur BG'),
                    ('solid', 'Solid'),
                    ('gradient', 'Gradient'),
                  ])
                    InkWell(
                      onTap: () {
                        _pushUndo('Canvas BG: ${m.$2}');
                        _set(() => _canvasBgMode = m.$1);
                        _recordActionStep('canvas_bg_mode', 'Canvas BG: ${m.$2}', {'mode': m.$1});
                      },
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: _canvasBgMode == m.$1
                              ? const Color(0xFF06B6D4).withAlpha(48)
                              : th.bgSurface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: _canvasBgMode == m.$1
                                ? const Color(0xFF22D3EE)
                                : th.border,
                          ),
                        ),
                        child: Text(m.$2,
                            style: const TextStyle(
                                fontSize: 9.6, color: Colors.white)),
                      ),
                    ),
                ],
              ),
              if (_canvasBgMode == 'solid') ...[
                const SizedBox(height: 5),
                StudioColorSwatchButton(
                  label: 'Background Color',
                  color: _canvasBgColor1,
                  onColorPicked: (c) {
                    _pushUndo('Canvas BG Color');
                    _set(() => _canvasBgColor1 = c);
                    _scheduleCanvasTick();
                  },
                ),
              ],
              if (_canvasBgMode == 'gradient') ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'CANVAS MULTI-STOP GRADIENT',
                        style: TextStyle(
                          fontSize: 8.8,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.4,
                          color: _proAccentLight,
                        ),
                      ),
                    ),
                    Tooltip(
                      message: 'Switch to Interactive Gradient Tool (G) on Canvas',
                      child: InkWell(
                        onTap: () => _selectTool(PsTool.gradient),
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _proAccent.withAlpha(38),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                                color: _proAccent.withAlpha(140), width: 0.8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.gradient_rounded,
                                  size: 11, color: _proAccentLight),
                              SizedBox(width: 3),
                              Text('Gradient Tool',
                                  style: TextStyle(
                                      fontSize: 8.6,
                                      fontWeight: FontWeight.w600,
                                      color: _proAccentLight)),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                _buildProMultiStopGradientEditor(
                  colors: _canvasBgGradColors,
                  stops: _canvasBgGradStops,
                  style: _canvasBgGradStyle,
                  reverse: _canvasBgGradReverse,
                  angleDeg: _canvasBgGradAngleDeg,
                  selectedStopIdx: _selectedCanvasBgGradStopIdx,
                  onSelectStop: (idx) =>
                      _set(() => _selectedCanvasBgGradStopIdx = idx),
                  onStopsChanged: (nc, ns) {
                    _pushUndo('Canvas Gradient Stops');
                    _set(() {
                      _canvasBgGradColors = List<Color>.from(nc);
                      _canvasBgGradStops = List<double>.from(ns);
                      _canvasBgColor1 = nc.first;
                      _canvasBgColor2 = nc.last;
                    });
                    _scheduleCanvasTick();
                  },
                  onStyleChanged: (st) {
                    _pushUndo('Canvas Gradient Style');
                    _set(() => _canvasBgGradStyle = st);
                    _scheduleCanvasTick();
                  },
                  onReverseChanged: (rev) {
                    _pushUndo('Reverse Canvas Gradient');
                    _set(() => _canvasBgGradReverse = rev);
                    _scheduleCanvasTick();
                  },
                  onAngleChanged: (deg) {
                    _set(() => _canvasBgGradAngleDeg = deg);
                    _scheduleCanvasTick();
                  },
                  onApplyPreset: (gp) {
                    _pushUndo('Canvas Gradient: ${gp.name}');
                    _set(() {
                      _canvasBgGradColors = List<Color>.from(gp.colors);
                      _canvasBgGradStops = List<double>.from(gp.stops);
                      _canvasBgColor1 = gp.colors.first;
                      _canvasBgColor2 = gp.colors.last;
                      _canvasBgGradStyle = gp.style;
                      _selectedCanvasBgGradStopIdx = 0;
                    });
                    _scheduleCanvasTick();
                  },
                  onResetGradient: () {
                    _pushUndo('Reset Canvas Gradient');
                    _set(() {
                      _canvasBgGradColors = [
                        const Color(0xFF0F172A),
                        const Color(0xFF1E1B4B),
                      ];
                      _canvasBgGradStops = [0.0, 1.0];
                      _canvasBgColor1 = const Color(0xFF0F172A);
                      _canvasBgColor2 = const Color(0xFF1E1B4B);
                      _canvasBgGradStyle = 'linear';
                      _canvasBgGradAngleDeg = 135.0;
                      _canvasBgGradReverse = false;
                      _selectedCanvasBgGradStopIdx = 0;
                    });
                    _scheduleCanvasTick();
                  },
                ),
              ],
              if (_canvasBgMode == 'blur')
                _miniSlider('BG Blur', _canvasBgBlur, 4, 60,
                    (v) => _set(() => _canvasBgBlur = v),
                    suffix: 'px', resetValue: 24.0),
              const SizedBox(height: 6),
              Builder(builder: (_) {
                void commitCanvasSize() {
                  final w = int.tryParse(_customWCtrl.text.trim()) ?? _docWidth;
                  final h = int.tryParse(_customHCtrl.text.trim()) ?? _docHeight;
                  _applyCanvasSize(w, h, presetId: 'custom');
                  _studioFocusNode.requestFocus();
                }

                final int resetTargetW = (_prevDocWidth != _docWidth ||
                        _prevDocHeight != _docHeight)
                    ? _prevDocWidth
                    : _origDocWidth;
                final int resetTargetH = (_prevDocWidth != _docWidth ||
                        _prevDocHeight != _docHeight)
                    ? _prevDocHeight
                    : _origDocHeight;
                final bool canResetSize =
                    _docWidth != resetTargetW || _docHeight != resetTargetH;

                _customWFocusNode.onKeyEvent = (_, ev) =>
                    _handlePsNumericArrowKey(
                      event: ev,
                      controller: _customWCtrl,
                      fallbackValue: _docWidth.toDouble(),
                      min: 64.0,
                      max: 4096.0,
                      onEscape: () {
                        _customWCtrl.text = '$_docWidth';
                        _studioFocusNode.requestFocus();
                      },
                      onSubmit: commitCanvasSize,
                      onValueStepped: (_) {},
                    );
                _customHFocusNode.onKeyEvent = (_, ev) =>
                    _handlePsNumericArrowKey(
                      event: ev,
                      controller: _customHCtrl,
                      fallbackValue: _docHeight.toDouble(),
                      min: 64.0,
                      max: 4096.0,
                      onEscape: () {
                        _customHCtrl.text = '$_docHeight';
                        _studioFocusNode.requestFocus();
                      },
                      onSubmit: commitCanvasSize,
                      onValueStepped: (_) {},
                    );
                return Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _customWCtrl,
                        focusNode: _customWFocusNode,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                            fontSize: 10.5, fontFamily: 'Consolas'),
                        decoration: const InputDecoration(
                            labelText: 'W', isDense: true),
                        onSubmitted: (_) => commitCanvasSize(),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: TextField(
                        controller: _customHCtrl,
                        focusNode: _customHFocusNode,
                        keyboardType: TextInputType.number,
                        style: const TextStyle(
                            fontSize: 10.5, fontFamily: 'Consolas'),
                        decoration: const InputDecoration(
                            labelText: 'H', isDense: true),
                        onSubmitted: (_) => commitCanvasSize(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Apply Canvas Size (or press Enter)',
                      child: OutlinedButton(
                        onPressed: commitCanvasSize,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 9),
                        ),
                        child: const Text('Set', style: TextStyle(fontSize: 10)),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Tooltip(
                      message: canResetSize
                          ? 'Reset Canvas Size to ${resetTargetW}×$resetTargetH'
                          : 'Canvas at original size (${_docWidth}×$_docHeight)',
                      child: InkWell(
                        onTap: canResetSize
                            ? () {
                                _applyCanvasSize(
                                  resetTargetW,
                                  resetTargetH,
                                  presetId: 'custom',
                                );
                                _studioFocusNode.requestFocus();
                              }
                            : null,
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 28,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: canResetSize
                                ? _proAccent.withAlpha(38)
                                : _proBgHeader,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color:
                                  canResetSize ? _proAccentLight : _proBorder,
                            ),
                          ),
                          child: Icon(
                            Icons.replay_rounded,
                            size: 14,
                            color: canResetSize
                                ? _proAccentLight
                                : _proTextDim.withAlpha(110),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightCutoutTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. 1-CLICK AI BACKGROUND REMOVAL + EDGE REFINE
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton.icon(
                onPressed: (_isBusy || sel == null || sel.type != 'image')
                    ? null
                    : _handleRemoveBackgroundOnSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                label: const Text('1-Click AI Background Removal',
                    style:
                        TextStyle(fontSize: 10.8, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 6),
              if (sel != null) ...[
                _miniSlider('Mask Feather', sel.maskFeather, 0, 30,
                    (v) => _set(() => sel.maskFeather = v),
                    suffix: 'px', activeColor: const Color(0xFF10B981)),
                _miniSlider('Edge Smooth', sel.edgeSmooth, 0, 12,
                    (v) => _set(() => sel.edgeSmooth = v),
                    suffix: 'px', activeColor: const Color(0xFF10B981)),
                _miniSlider('Spill Clean', sel.spillClean, 0, 1.0,
                    (v) => _set(() => sel.spillClean = v),
                    suffix: '%', activeColor: const Color(0xFF10B981)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. PHOTOSHOP LAYER MASK STUDIO
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.masks_rounded, size: 14, color: Color(0xFFFBBF24)),
                  SizedBox(width: 5),
                  Text('Photoshop Layer Mask (Brush Refine)',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton(
                      onPressed: sel == null
                          ? null
                          : () => _addOrToggleLayerMask(inverted: false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _proAccent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                      ),
                      child: Text(
                        sel?.hasMask == true ? 'Paint Mask (B)' : '+ Add Mask',
                        style: const TextStyle(
                            fontSize: 9.8, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: (sel == null || !sel.hasMask)
                          ? null
                          : () {
                              _pushUndo();
                              _set(() {
                                sel.maskInverted = !sel.maskInverted;
                                sel.invalidateMaskCache();
                              });
                            },
                      child: const Text('Invert Mask',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              if (sel != null && sel.hasMask) ...[
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          _set(() { sel.maskStrokes.clear(); sel.invalidateMaskCache(); });
                        },
                        style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 26)),
                        child: const Text('Clear Strokes',
                            style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _pushUndo();
                          _deleteLayerMaskOnly(sel);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          minimumSize: const Size(0, 26),
                        ),
                        child: const Text('Remove Mask',
                            style: TextStyle(fontSize: 9.5)),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. DROP SHADOW & CONTACT SHADOW (Thumbnails & E-Commerce)
        if (sel != null)
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: th.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioCompactToggle(
                  label: 'Drop Shadow (Cutout / Logo / Text)',
                  value: sel.dropShadowEnabled,
                  activeColor: const Color(0xFFA855F7),
                  onChanged: (v) {
                    _pushUndo();
                    _set(() => sel.dropShadowEnabled = v);
                  },
                ),
                if (sel.dropShadowEnabled) ...[
                  _miniSlider('Blur', sel.dropShadowBlur, 0, 80,
                      (v) => _set(() => sel.dropShadowBlur = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Opacity', sel.dropShadowOpacity, 0.05, 1.0,
                      (v) => _set(() => sel.dropShadowOpacity = v),
                      suffix: '%', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Offset X', sel.dropShadowOffsetX, -80, 80,
                      (v) => _set(() => sel.dropShadowOffsetX = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  _miniSlider('Offset Y', sel.dropShadowOffsetY, -80, 80,
                      (v) => _set(() => sel.dropShadowOffsetY = v),
                      suffix: 'px', activeColor: const Color(0xFFA855F7)),
                  StudioColorSwatchButton(
                    label: 'Shadow Color',
                    color: sel.dropShadowColor,
                    onColorPicked: (c) =>
                        _set(() => sel.dropShadowColor = c),
                  ),
                ],
                const Divider(height: 12),
                StudioCompactToggle(
                  label: 'Contact Shadow (Product Grounding)',
                  value: sel.contactShadowEnabled,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: (v) {
                    _pushUndo();
                    _set(() => sel.contactShadowEnabled = v);
                  },
                ),
                if (sel.contactShadowEnabled) ...[
                  _miniSlider('Strength', sel.contactShadowOpacity, 0.05, 0.95,
                      (v) => _set(() => sel.contactShadowOpacity = v),
                      suffix: '%'),
                  _miniSlider('Spread', sel.contactShadowSpread, 0.25, 1.25,
                      (v) => _set(() => sel.contactShadowSpread = v),
                      suffix: '%'),
                ],
              ],
            ),
          ),
        const SizedBox(height: 8),

        // 4. QUICK WATERMARK / BRAND STAMP
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Quick Brand Watermark Stamp',
                  style: TextStyle(
                      fontSize: 10.4,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 5),
              TextField(
                controller: _wmStampCtrl,
                focusNode: _wmStampFocusNode,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                    labelText: 'Stamp Text (Enter to Add)', isDense: true),
                onSubmitted: (_) {
                  _addWatermarkStampLayer(isLogo: false);
                  _studioFocusNode.requestFocus();
                },
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addWatermarkStampLayer(isLogo: false),
                      icon: const Icon(Icons.text_fields_rounded, size: 13),
                      label: const Text('+ Text Stamp',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _addWatermarkStampLayer(isLogo: true),
                      icon: const Icon(Icons.verified_rounded, size: 13),
                      label: const Text('+ Logo Stamp',
                          style: TextStyle(fontSize: 9.8)),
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

  Widget _buildRightColorTab(StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleOneTapAutoEnhance,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('One-Tap Auto Enhance',
                    style:
                        TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 5),
            OutlinedButton(
              onPressed: _resetAllColorGrading,
              child: const Text('Reset', style: TextStyle(fontSize: 10)),
            ),
          ],
        ),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            children: [
              _miniSlider('Brightness', _brightness, -0.5, 0.5,
                  (v) => _set(() => _brightness = v)),
              _miniSlider('Contrast', _contrast, 0.5, 1.8,
                  (v) => _set(() => _contrast = v)),
              _miniSlider('Saturation', _saturation, 0.0, 2.2,
                  (v) => _set(() => _saturation = v)),
              _miniSlider('Warmth', _warmth, -1.0, 1.0,
                  (v) => _set(() => _warmth = v)),
              _miniSlider('Highlights', _highlights, -1.0, 1.0,
                  (v) => _set(() => _highlights = v)),
              _miniSlider('Shadows', _shadows, -1.0, 1.0,
                  (v) => _set(() => _shadows = v)),
              _miniSlider('Vignette', _vignette, 0.0, 1.0,
                  (v) => _set(() => _vignette = v),
                  suffix: '%'),
              _miniSlider('Sharpen', _sharpen, 0.0, 1.0,
                  (v) => _set(() => _sharpen = v),
                  suffix: '%'),
              _miniSlider('Dehaze', _dehaze, -0.5, 1.0,
                  (v) => _set(() => _dehaze = v),
                  suffix: '%'),
              _miniSlider('Denoise', _noiseReduction, 0.0, 1.0,
                  (v) => _set(() => _noiseReduction = v),
                  suffix: '%'),
              _miniSlider('Film Grain', _filmGrain, 0.0, 1.0,
                  (v) => _set(() => _filmGrain = v),
                  suffix: '%'),
              _miniSlider('Bloom Glow', _bloomStrength, 0.0, 1.0,
                  (v) => _set(() => _bloomStrength = v),
                  suffix: '%'),
              _miniSlider('Halation', _halationStrength, 0.0, 1.0,
                  (v) => _set(() => _halationStrength = v),
                  suffix: '%'),
            ],
          ),
        ),
        const SizedBox(height: 7),
        // PHOTOSHOP 2026 PRO TOOLS: HARMONIZE, SELECTIVE COLOR & CREATIVE FX FILTERS!
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleColorHarmonizeSelected,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0EA5E9),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.auto_fix_high_rounded, size: 13),
                label: const Text('Harmonize', style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: OutlinedButton(
                onPressed: _isBusy ? null : _openSelectiveColorReplaceDialog,
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 7)),
                child: const Text('Replace Color', style: TextStyle(fontSize: 9.4)),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: OutlinedButton(
                onPressed: _isBusy ? null : _openCreativeFxFiltersDialog,
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 7)),
                child: const Text('FX Filters', style: TextStyle(fontSize: 9.4)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        // INTERACTIVE STUDIO RELIGHT (Photoshop 2026 Spotlight / Rim Light!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _relightEnabled ? _proAccent : th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StudioCompactToggle(
                label: 'Studio Relight Spotlight',
                value: _relightEnabled,
                onChanged: (v) {
                  _set(() => _relightEnabled = v);
                  _scheduleCanvasTick();
                },
              ),
              if (_relightEnabled) ...[
                const SizedBox(height: 5),
                StudioColorSwatchButton(
                  label: 'Light Color',
                  color: _relightColor,
                  onColorPicked: (c) {
                    _set(() => _relightColor = c);
                    _scheduleCanvasTick();
                  },
                ),
                const SizedBox(height: 4),
                _miniSlider('Pos X', _relightX, 0.0, 1.0, (v) {
                  _set(() => _relightX = v);
                  _scheduleCanvasTick();
                }, suffix: '%', recordUndo: false),
                _miniSlider('Pos Y', _relightY, 0.0, 1.0, (v) {
                  _set(() => _relightY = v);
                  _scheduleCanvasTick();
                }, suffix: '%', recordUndo: false),
                _miniSlider('Intensity', _relightIntensity, 0.05, 1.0, (v) {
                  _set(() => _relightIntensity = v);
                  _scheduleCanvasTick();
                }, suffix: '%', recordUndo: false),
                _miniSlider('Spread', _relightSpread, 0.15, 1.2, (v) {
                  _set(() => _relightSpread = v);
                  _scheduleCanvasTick();
                }, suffix: '%', recordUndo: false),
              ],
            ],
          ),
        ),
        const SizedBox(height: 7),
        // LIVE RGB HISTOGRAM & AUTO 5-COLOR PALETTE EXTRACTOR!
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.bar_chart_rounded, size: 13.5, color: _proAccentLight),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'RGB HISTOGRAM & PALETTE',
                      style: TextStyle(fontSize: 9.2, fontWeight: FontWeight.w700, color: _proText),
                    ),
                  ),
                  InkWell(
                    onTap: _computeHistogramAndPalette,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: _proAccent.withAlpha(48),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proAccent),
                      ),
                      child: const Text('Analyze',
                          style: TextStyle(fontSize: 9.0, fontWeight: FontWeight.w700, color: _proText)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              SizedBox(
                height: 54,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    color: const Color(0xFF141518),
                    child: CustomPaint(
                      painter: _PsHistogramPainter(r: _histR, g: _histG, b: _histB),
                    ),
                  ),
                ),
              ),
              if (_extractedPalette.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final sw in _extractedPalette)
                      Expanded(
                        child: Tooltip(
                          message: 'Click to set Foreground: ${ColorUtils.toHex(sw)}',
                          child: InkWell(
                            onTap: () => _set(() {
                              _activeColor = sw;
                              _statusText = 'Picked Palette Color: ${ColorUtils.toHex(sw)}';
                            }),
                            child: Container(
                              height: 20,
                              margin: const EdgeInsets.only(right: 3),
                              decoration: BoxDecoration(
                                color: sw,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: Colors.white30),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 7),
        // PHOTOSHOP INTERACTIVE RGB + MASTER CURVES GRAPH!
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.show_chart_rounded,
                      size: 13.5, color: _proAccentLight),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'CURVES (RGB / CHANNEL)',
                      style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: _proText,
                      ),
                    ),
                  ),
                  for (final ch in const [
                    ('rgb', 'RGB', Color(0xFFE5E7EB)),
                    ('r', 'R', Color(0xFFEF4444)),
                    ('g', 'G', Color(0xFF22C55E)),
                    ('b', 'B', Color(0xFF3B82F6)),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: InkWell(
                        onTap: () => _set(() => _curveChannel = ch.$1),
                        borderRadius: BorderRadius.circular(3),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: _curveChannel == ch.$1
                                ? ch.$3.withAlpha(55)
                                : _proBgControl,
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(
                              color: _curveChannel == ch.$1
                                  ? ch.$3
                                  : _proBorderSubtle,
                            ),
                          ),
                          child: Text(
                            ch.$2,
                            style: TextStyle(
                              fontSize: 8.8,
                              fontWeight: FontWeight.w700,
                              color: ch.$3,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              // Photoshop Curves Preset Dropdown + Reset Button!
              Row(
                children: [
                  const Text(
                    'Preset:',
                    style: TextStyle(
                      fontSize: 9.4,
                      fontWeight: FontWeight.w600,
                      color: _proTextMuted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Container(
                      height: 25,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _proBgControl,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _hasActiveCurves ? _proAccent : _proBorder,
                        ),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _PsCurvesPresets.all.any(
                                  (p) => p.id == _selectedCurvePresetId)
                              ? _selectedCurvePresetId
                              : 'custom',
                          isDense: true,
                          isExpanded: true,
                          dropdownColor: _proBgPanel,
                          icon: const Icon(Icons.arrow_drop_down_rounded,
                              size: 16, color: _proTextMuted),
                          style: const TextStyle(
                            fontSize: 9.8,
                            fontWeight: FontWeight.w600,
                            color: _proText,
                          ),
                          items: [
                            if (_selectedCurvePresetId == 'custom')
                              const DropdownMenuItem<String>(
                                value: 'custom',
                                child: Text('Custom Curve',
                                    style: TextStyle(color: _proAccentLight)),
                              ),
                            for (final pr in _PsCurvesPresets.all)
                              DropdownMenuItem<String>(
                                value: pr.id,
                                child: Text(
                                  pr.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (v) {
                            if (v == null || v == 'custom') return;
                            _applyCurvePreset(v);
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Tooltip(
                    message: 'Reset Active Curve Channel (or Click Reset All)',
                    child: InkWell(
                      onTap: () => _resetCurves(activeChannelOnly: false),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 25,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: _proBorderSubtle),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.restart_alt_rounded,
                              size: 13,
                              color: _hasActiveCurves
                                  ? _proAccentLight
                                  : _proTextDim,
                            ),
                            const SizedBox(width: 2),
                            Text(
                              'Reset',
                              style: TextStyle(
                                fontSize: 9.0,
                                fontWeight: FontWeight.w600,
                                color: _hasActiveCurves
                                    ? _proText
                                    : _proTextDim,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _PsCurvesGraphWidget(
                points: _curveChannel == 'r'
                    ? _curveR
                    : (_curveChannel == 'g'
                        ? _curveG
                        : (_curveChannel == 'b' ? _curveB : _curveMaster)),
                lineColor: _curveChannel == 'r'
                    ? const Color(0xFFEF4444)
                    : (_curveChannel == 'g'
                        ? const Color(0xFF22C55E)
                        : (_curveChannel == 'b'
                            ? const Color(0xFF3B82F6)
                            : const Color(0xFFE5E7EB))),
                ghostMaster: _curveChannel == 'rgb' ? null : _curveMaster,
                ghostR: _curveChannel == 'r' ? null : _curveR,
                ghostG: _curveChannel == 'g' ? null : _curveG,
                ghostB: _curveChannel == 'b' ? null : _curveB,
                histR: _histR,
                histG: _histG,
                histB: _histB,
                onDragStart: () => _pushUndo('Curves (${_curveChannel.toUpperCase()})'),
                onDoubleTapReset: () => _resetCurves(activeChannelOnly: true),
                onChanged: (nextPts) {
                  _set(() {
                    _selectedCurvePresetId = 'custom';
                    if (_curveChannel == 'r') {
                      _curveR = nextPts;
                    } else if (_curveChannel == 'g') {
                      _curveG = nextPts;
                    } else if (_curveChannel == 'b') {
                      _curveB = nextPts;
                    } else {
                      _curveMaster = nextPts;
                    }
                  });
                  _scheduleCanvasTick();
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // LUT & Film Presets Strip
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('LUT & Film Presets',
                      style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  const Spacer(),
                  InkWell(
                    onTap: _pickCustomLut,
                    child: const Text('+ .CUBE',
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF22D3EE))),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final lut in FFmpegService.builtInLutPack)
                    InkWell(
                      onTap: () => _selectBuiltInLut(lut.id, lut.name),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              Color(lut.c1).withAlpha(140),
                              Color(lut.c2).withAlpha(140),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _selectedLutId == lut.id
                                ? Colors.white
                                : Colors.white24,
                            width: _selectedLutId == lut.id ? 1.6 : 0.8,
                          ),
                        ),
                        child: Text(
                          lut.name,
                          style: const TextStyle(
                            fontSize: 9.2,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_activeLutMatrix != null) ...[
                const SizedBox(height: 6),
                _miniSlider('LUT Mix', _lutIntensity, 0.0, 1.0,
                    (v) => _set(() => _lutIntensity = v),
                    suffix: '%', activeColor: const Color(0xFFA855F7)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightBatchAndExportTab(StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Export Format & Quality Settings
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Export Format & Quality (Save As Copy)',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final f in const [
                    ('png', 'PNG (Alpha)'),
                    ('jpg', 'JPG'),
                    ('webp', 'WEBP'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: () => _set(() => _exportFormat = f.$1),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _exportFormat == f.$1
                                  ? const Color(0xFF06B6D4).withAlpha(50)
                                  : th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _exportFormat == f.$1
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Text(f.$2,
                                style: const TextStyle(
                                    fontSize: 9.5, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_exportFormat != 'png') ...[
                const SizedBox(height: 5),
                _miniSlider('Quality', _exportQuality.toDouble(), 50, 100,
                    (v) => _set(() => _exportQuality = v.round()),
                    suffix: '%'),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // Batch Image Enhancer
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.burst_mode_rounded,
                      size: 14, color: Color(0xFFC084FC)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'Batch Image Enhancer (${_batchImagePaths.length})',
                      style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  if (_batchImagePaths.isNotEmpty)
                    InkWell(
                      onTap: () => _set(() => _batchImagePaths.clear()),
                      child: const Text('Clear',
                          style: TextStyle(fontSize: 9.5, color: Colors.redAccent)),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy
                          ? null
                          : () async {
                              final res = await FilePicker.platform.pickFiles(
                                dialogTitle: 'Select Multiple Images for Batch',
                                type: FileType.image,
                                allowMultiple: true,
                              );
                              if (res == null) return;
                              _set(() {
                                for (final pth in res.paths.whereType<String>()) {
                                  if (!_batchImagePaths.contains(pth)) {
                                    _batchImagePaths.add(pth);
                                  }
                                }
                              });
                            },
                      icon: const Icon(Icons.add_rounded, size: 13),
                      label: const Text('+ Pick Images',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                  if (widget.projectImagePaths.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () => _set(() {
                        for (final pth in widget.projectImagePaths) {
                          if (!_batchImagePaths.contains(pth)) {
                            _batchImagePaths.add(pth);
                          }
                        }
                      }),
                      child: const Text('+ Project',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                value: _batchResizePreset,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.8, color: Colors.white),
                decoration:
                    const InputDecoration(labelText: 'Batch Resize', isDense: true),
                items: const [
                  DropdownMenuItem(value: 'keep', child: Text('Keep Original Size')),
                  DropdownMenuItem(value: '1920x1080', child: Text('1920×1080 (16:9)')),
                  DropdownMenuItem(value: '1080x1080', child: Text('1080×1080 (1:1 Product)')),
                  DropdownMenuItem(value: '1080x1920', child: Text('1080×1920 (9:16 Reels)')),
                  DropdownMenuItem(value: '1080x1350', child: Text('1080×1350 (4:5 Post)')),
                ],
                onChanged: (v) =>
                    _set(() => _batchResizePreset = v ?? 'keep'),
              ),
              const SizedBox(height: 4),
              StudioCompactToggle(
                label: 'Apply Current Color Grade & LUT',
                value: _batchApplyColorGrade,
                onChanged: (v) => _set(() => _batchApplyColorGrade = v),
              ),
              StudioCompactToggle(
                label: '1-Click AI Background Removal',
                value: _batchApplyRemoveBg,
                activeColor: const Color(0xFF10B981),
                onChanged: (v) => _set(() => _batchApplyRemoveBg = v),
              ),
              StudioCompactToggle(
                label: 'Apply Brand Watermark Stamp',
                value: _batchApplyWatermark,
                activeColor: const Color(0xFFA855F7),
                onChanged: (v) => _set(() => _batchApplyWatermark = v),
              ),
              if (_batchApplyWatermark) ...[
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        focusNode: _batchWmFocusNode,
                        style: const TextStyle(fontSize: 10.5),
                        decoration: InputDecoration(
                          labelText: 'Watermark Text',
                          hintText: _batchWatermarkText,
                          isDense: true,
                        ),
                        onChanged: (v) => _batchWatermarkText = v,
                        onSubmitted: (v) {
                          _batchWatermarkText = v;
                          _studioFocusNode.requestFocus();
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: () async {
                        final r = await FilePicker.platform
                            .pickFiles(type: FileType.image);
                        if (r?.files.single.path != null) {
                          _set(() =>
                              _batchWatermarkLogoPath = r!.files.single.path);
                        }
                      },
                      child: Text(
                        _batchWatermarkLogoPath == null ? 'Logo' : 'Logo ✓',
                        style: const TextStyle(fontSize: 9.8),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: (_isBusy || _batchImagePaths.isEmpty)
                    ? null
                    : _runBatchImageEnhancer,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.play_arrow_rounded, size: 15),
                label: Text(
                  'Run Batch on ${_batchImagePaths.length} Image(s)',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Builds visible top-to-bottom display list honoring collapsed Layer Group folders!

  Widget _buildRightAiStudioTab(StudioThemePalette th) {
    final hasKey = AiToolsService.geminiApiKey.trim().isNotEmpty;
    final hasSelection = (_selectionRect != null &&
            _selectionRect!.width.abs() > 4 &&
            _selectionRect!.height.abs() > 4) ||
        _penNodes.length >= 3 ||
        (_selectedLayer?.hasMask == true &&
            (_selectedLayer?.maskStrokes.isNotEmpty ?? false));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. Free & Cloud Text-to-Image Provider Selector + Settings Bar
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proAccent.withAlpha(110)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.auto_awesome_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'TEXT-TO-IMAGE PROVIDER (FREE)',
                      style: TextStyle(
                        fontSize: 9.4,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                        color: _proText,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _showAiProviderSettingsDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _proBgControl,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.settings_outlined,
                              size: 11, color: _proAccentLight),
                          const SizedBox(width: 3),
                          Text(
                            hasKey ? 'Keys ✓' : 'Settings',
                            style: const TextStyle(fontSize: 9.0, color: _proText),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: _proBgHeader,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(color: _proBorder),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    value: AiImageService.freeGenSettings.selectedProvider,
                    isExpanded: true,
                    isDense: true,
                    dropdownColor: _proBgPanel,
                    style: const TextStyle(fontSize: 10.2, color: _proText),
                    items: [
                      for (final pItem in FreeImageGenSettings.providers)
                        DropdownMenuItem<String>(
                          value: pItem.id,
                          child: Text(
                            pItem.label,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10.2),
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v == null) return;
                      final cur = AiImageService.freeGenSettings;
                      AiImageService.saveFreeGenSettings(
                        cur.copyWith(selectedProvider: v),
                      );
                      _set(() {
                        _statusText =
                            'Selected Text-to-Image Provider: ${FreeImageGenSettings.labelFor(v)}';
                      });
                    },
                  ),
                ),
              ),
              if (_isBusy) ...[
                const SizedBox(height: 6),
                SizedBox(
                  height: 26,
                  child: ElevatedButton.icon(
                    onPressed: _cancelActiveAiTask,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _proDanger,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      minimumSize: const Size(0, 26),
                    ),
                    icon: const Icon(Icons.stop_circle_outlined, size: 13),
                    label: const Text(
                      'Cancel Active AI Request (Esc)',
                      style:
                          TextStyle(fontSize: 9.6, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 1. OFFLINE / HYBRID CPU-FRIENDLY AI TOOLS
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.memory_rounded,
                      size: 13.5, color: Color(0xFF22D3EE)),
                  SizedBox(width: 5),
                  Text('OFFLINE / FAST AI IMAGE TOOLS',
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.4,
                          color: Color(0xFF67E8F9))),
                ],
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiMagicEraser,
                style: ElevatedButton.styleFrom(
                  backgroundColor: hasSelection
                      ? const Color(0xFFF59E0B)
                      : th.bgSurface,
                  foregroundColor: hasSelection ? Colors.black : Colors.white70,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.auto_fix_normal_rounded, size: 14),
                label: Text(
                  hasSelection
                      ? 'AI Magic Eraser (Erase Selected Area)'
                      : 'AI Magic Eraser (Select M / P / Mask First)',
                  style: const TextStyle(
                      fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiSmartSelect,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.ads_click_rounded,
                          size: 13, color: Color(0xFF38BDF8)),
                      label: const Text('Smart Select',
                          style: TextStyle(fontSize: 9.5)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiLowLightRelight,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 28),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.wb_sunny_rounded,
                          size: 13, color: Color(0xFFFBBF24)),
                      label: const Text('AI Relight',
                          style: TextStyle(fontSize: 9.5)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _isBusy ? null : () => _handleAiUpscale(2),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        minimumSize: const Size(0, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.hd_rounded, size: 14),
                      label: const Text('Upscale 2x',
                          style: TextStyle(
                              fontSize: 9.8, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : () => _handleAiUpscale(4),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 28),
                        padding: EdgeInsets.zero,
                      ),
                      icon: const Icon(Icons.four_k_rounded, size: 14),
                      label: const Text('Upscale 4x',
                          style: TextStyle(fontSize: 9.8)),
                    ),
                  ),
                ],
              ),
              const Divider(height: 12),
              _miniSlider('DSLR Bokeh', _depthBokehSigma, 4, 42,
                  (v) => _set(() => _depthBokehSigma = v),
                  suffix: 'px', activeColor: const Color(0xFFC084FC)),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiTextBehindSubject,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.flip_to_back_rounded, size: 14),
                label: const Text('Text Behind Subject + Depth Bokeh',
                    style:
                        TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. CLOUD GENERATIVE AI (FIREFLY LEVEL)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _proBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 13.5, color: Color(0xFFD8B4FE)),
                  SizedBox(width: 5),
                  Text('GENERATIVE AI (FILL / EXPAND / BG / OCR)',
                      style: TextStyle(
                          fontSize: 9.8,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.3,
                          color: _proText)),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _genFillPromptCtrl,
                focusNode: _genFillFocusNode,
                style: const TextStyle(fontSize: 10.8),
                decoration: const InputDecoration(
                  labelText: 'Generative Fill Prompt (Enter to Run)',
                  hintText: 'e.g. dark marble podium with warm rim light',
                  isDense: true,
                ),
                onSubmitted: (_) {
                  if (!_isBusy) _handleAiGenerativeFill();
                },
              ),
              const SizedBox(height: 5),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiGenerativeFill,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                label: const Text('AI Generative Fill (In Selection)',
                    style:
                        TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 7),
              const Text('AI Generative Expand (Outpainting):',
                  style: TextStyle(fontSize: 9.6, color: Colors.white60)),
              const SizedBox(height: 4),
              Row(
                children: [
                  for (final ex in const [
                    ('16:9', 1920, 1080),
                    ('9:16', 1080, 1920),
                    ('1:1', 1080, 1080),
                    ('4:5', 1080, 1350),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: OutlinedButton(
                          onPressed: _isBusy
                              ? null
                              : () => _handleAiGenerativeExpand(ex.$2, ex.$3),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 25),
                            padding: EdgeInsets.zero,
                          ),
                          child: Text(ex.$1,
                              style: const TextStyle(fontSize: 9.4)),
                        ),
                      ),
                    ),
                ],
              ),
              const Divider(height: 12),
              TextField(
                controller: _studioBgPromptCtrl,
                focusNode: _studioBgFocusNode,
                style: const TextStyle(fontSize: 10.6),
                decoration: const InputDecoration(
                  labelText: 'AI Studio Background Prompt (Enter to Gen)',
                  isDense: true,
                ),
                onSubmitted: (_) {
                  if (!_isBusy) _handleAiStudioBackground();
                },
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiStudioBackground,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 27),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.wallpaper_rounded,
                          size: 13, color: Color(0xFFF472B6)),
                      label: const Text('Gen Studio BG',
                          style: TextStyle(fontSize: 9.4)),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isBusy ? null : _handleAiEditTextInsideImage,
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 27),
                          padding: const EdgeInsets.symmetric(horizontal: 5)),
                      icon: const Icon(Icons.document_scanner_rounded,
                          size: 13, color: Color(0xFF4ADE80)),
                      label: const Text('Edit Image Text',
                          style: TextStyle(fontSize: 9.4)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              ElevatedButton.icon(
                onPressed: _isBusy ? null : _handleAiThumbnailAssistant,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _proAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.tips_and_updates_rounded, size: 14),
                label: const Text('AI Thumbnail Assistant (Urdu + EN Titles)',
                    style:
                        TextStyle(fontSize: 9.8, fontWeight: FontWeight.bold)),
              ),
              if (_lastThumbSuggestion != null) ...[
                const SizedBox(height: 7),
                Text(
                  _lastThumbSuggestion!.layoutTip,
                  style: const TextStyle(
                      fontSize: 9.4, color: Color(0xFF67E8F9)),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final t in [
                      ..._lastThumbSuggestion!.englishTitles,
                      ..._lastThumbSuggestion!.urduTitles,
                    ])
                      InkWell(
                        onTap: () {
                          _addTextLayerAt(
                            Offset(_docWidth / 2.0, _docHeight * 0.25),
                            initialText: t,
                          );
                          final sel = _selectedLayer;
                          if (sel != null && sel.type == 'text') {
                            _set(() {
                              sel.textColor =
                                  Color(_lastThumbSuggestion!.textColorValue);
                              sel.strokeColor =
                                  Color(_lastThumbSuggestion!.strokeColorValue);
                              sel.strokeWidth = 6.0;
                              sel.dropShadowEnabled = true;
                            });
                          }
                        },
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: th.bgSurface,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: const Color(0xFF22D3EE).withAlpha(110)),
                          ),
                          child: Text(t,
                              style: const TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white)),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 3. ON-DEMAND OFFLINE AI MODEL MANAGER (Zero bloat until downloaded!)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _proBgCard,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.download_for_offline_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'OFFLINE AI MODELS (${AiImageService.installedModelCount}/${AiImageService.allModels.length})',
                      style: const TextStyle(
                        fontSize: 9.8,
                        fontWeight: FontWeight.bold,
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              for (final m in AiImageService.allModels)
                () {
                  final installed = AiImageService.isModelInstalled(m.id);
                  final isDl = _downloadingModelId == m.id;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 7, vertical: 5),
                    decoration: BoxDecoration(
                      color: th.bgSurface,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: installed
                            ? const Color(0xFF10B981).withAlpha(110)
                            : th.border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${m.name} (${m.sizeLabel})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    m.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 8.6,
                                      color: Colors.white54,
                                    ),
                                  ),
                                  Text(
                                    AiImageService.runtimeStatusLabel(m.id),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 8.2,
                                      fontWeight: FontWeight.w600,
                                      color: installed
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF67E8F9),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 5),
                            if (m.isBuiltIn)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: _proBgControl,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: _proBorder),
                                ),
                                child: const Text(
                                  'Ready',
                                  style: TextStyle(
                                    fontSize: 8.8,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4ADE80),
                                  ),
                                ),
                              )
                            else if (installed)
                              InkWell(
                                onTap: () {
                                  AiImageService.deleteModel(m.id);
                                  _set(() => _statusText =
                                      'Removed ${m.name} from disk.');
                                },
                                child: const Icon(Icons.check_circle_rounded,
                                    size: 16, color: Color(0xFF4ADE80)),
                              )
                            else if (isDl)
                              InkWell(
                                onTap: AiImageService.cancelActiveTask,
                                child: const Icon(Icons.cancel_rounded,
                                    size: 16, color: Colors.redAccent),
                              )
                            else
                              OutlinedButton(
                                onPressed: _downloadingModelId != null
                                    ? null
                                    : () => _downloadOfflineAiModel(m.id),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 22),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7),
                                ),
                                child: const Text('Get',
                                    style: TextStyle(fontSize: 9)),
                              ),
                          ],
                        ),
                        if (isDl) ...[
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                            value: _modelDownloadProgress,
                            minHeight: 2.5,
                            color: const Color(0xFF22D3EE),
                          ),
                        ],
                      ],
                    ),
                  );
                }(),
            ],
          ),
        ),
      ],
    );
  }

  /// Reusable Full Live Editable Text Layer Effects Panel
  /// (Layer Opacity, Solid/Gradient Fill, Stroke, OUTER GLOW, DROP SHADOW, BG Box)
  Widget _buildTextEffectsEditorControls(PsLayer txtL, StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1-Click Urdu Nastaliq & Viral YouTube Thumbnail Quick Style Pills!
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          decoration: BoxDecoration(
            color: th.bgSurface,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFFFACC15).withAlpha(90)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.auto_awesome_rounded,
                      size: 11.5, color: Color(0xFFFACC15)),
                  SizedBox(width: 4),
                  Text(
                    'URDU & THUMBNAIL PRO PRESETS',
                    style: TextStyle(
                      fontSize: 8.4,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4,
                      color: Color(0xFFFDE047),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final pr in <({
                    String label,
                    Color bg,
                    VoidCallback apply,
                  })>[
                    (
                      label: 'اردو ڈبل بارڈر (Yellow)',
                      bg: const Color(0xFF854D0E),
                      apply: () {
                        _pushUndo('Urdu Yellow Double Border');
                        _set(() {
                          txtL.textColor = const Color(0xFFFACC15);
                          txtL.textHasGradient = false;
                          txtL.strokeColor = const Color(0xFF000000);
                          txtL.strokeWidth = 7.0;
                          txtL.textOuterStrokeEnabled = true;
                          txtL.textOuterStrokeColor = const Color(0xFFFFFFFF);
                          txtL.textOuterStrokeWidth = 6.0;
                          txtL.dropShadowEnabled = true;
                          txtL.dropShadowColor = const Color(0xFF000000);
                          txtL.dropShadowBlur = 18.0;
                          txtL.dropShadowOffsetY = 10.0;
                          txtL.dropShadowOpacity = 0.85;
                          if (RegExp(r'[\u0600-\u06FF]').hasMatch(txtL.text)) {
                            txtL.isRtl = true;
                            if (txtL.lineHeight < 1.45) txtL.lineHeight = 1.52;
                          }
                          _statusText =
                              'Applied Urdu Yellow + Black/White Double Border Preset!';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    (
                      label: 'Breaking Ribbon (Slant)',
                      bg: const Color(0xFF991B1B),
                      apply: () {
                        _pushUndo('Breaking Slanted Ribbon');
                        _set(() {
                          txtL.textColor = const Color(0xFFFFFFFF);
                          txtL.textHasGradient = false;
                          txtL.strokeColor = const Color(0xFF000000);
                          txtL.strokeWidth = 3.5;
                          txtL.textOuterStrokeEnabled = false;
                          txtL.textHasBg = true;
                          txtL.textBgColor = const Color(0xFFDC2626);
                          txtL.textBgOpacity = 0.96;
                          txtL.textBgRadius = 6.0;
                          txtL.textBgSkew = 0.22;
                          txtL.textBgPadX = 28.0;
                          txtL.textBgPadY = 12.0;
                          txtL.dropShadowEnabled = true;
                          txtL.dropShadowOpacity = 0.70;
                          _statusText =
                              'Applied Slanted Breaking News Ribbon Highlight!';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    (
                      label: 'White + Red/Black 2x',
                      bg: const Color(0xFF1E3A8A),
                      apply: () {
                        _pushUndo('White + Black/Red Double Outline');
                        _set(() {
                          txtL.textColor = const Color(0xFFFFFFFF);
                          txtL.textHasGradient = false;
                          txtL.strokeColor = const Color(0xFF000000);
                          txtL.strokeWidth = 6.0;
                          txtL.textOuterStrokeEnabled = true;
                          txtL.textOuterStrokeColor = const Color(0xFFEF4444);
                          txtL.textOuterStrokeWidth = 7.0;
                          txtL.dropShadowEnabled = true;
                          txtL.dropShadowOpacity = 0.80;
                          _statusText =
                              'Applied Viral White + Black/Red Double Outline!';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    (
                      label: 'نستعلیق Line Fix',
                      bg: const Color(0xFF065F46),
                      apply: () {
                        _pushUndo('Nastaliq RTL & Leading Comfort');
                        _set(() {
                          txtL.isRtl = true;
                          txtL.lineHeight = 1.58;
                          txtL.wordSpacing = 4.0;
                          _statusText =
                              'Applied Urdu Nastaliq RTL + 1.58x Anti-Clip Line Spacing!';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                  ])
                    InkWell(
                      onTap: pr.apply,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6.5, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: pr.bg.withAlpha(155),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          pr.label,
                          style: const TextStyle(
                            fontSize: 8.8,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),

        // Layer Opacity
        _miniSlider(
          'Opacity',
          txtL.opacity,
          0.05,
          1.0,
          (v) => _set(() => txtL.opacity = v),
          suffix: '%',
        ),

        // Text Color + Outline Color (Explicit Visible Labels + Direct Spectrum Picker + Instant Repaint!)
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'TEXT COLOR',
                    style: TextStyle(
                      fontSize: 8.6,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: _proAccentLight,
                    ),
                  ),
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => _showPsColorPickerDialog(
                      title: 'Text Color',
                      initialColor: txtL.textColor,
                      onPicked: (c) {
                        _pushUndo('Text Color');
                        _set(() {
                          txtL.textColor = c;
                          txtL.textHasGradient = false;
                          _activeColor = c;
                          _statusText = 'Text Color: ${ColorUtils.toHex(c)}';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: _proAccent.withAlpha(130)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(
                              color: txtL.textColor,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: Colors.white54),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              ColorUtils.toHex(txtL.textColor).toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.8,
                                fontFamily: 'Consolas',
                                color: _proText,
                              ),
                            ),
                          ),
                          const Icon(Icons.colorize_rounded,
                              size: 13, color: _proAccentLight),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    txtL.strokeWidth > 0.2
                        ? 'OUTLINE COLOR'
                        : 'OUTLINE (0px)',
                    style: const TextStyle(
                      fontSize: 8.6,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                      color: _proTextMuted,
                    ),
                  ),
                  const SizedBox(height: 3),
                  InkWell(
                    onTap: () => _showPsColorPickerDialog(
                      title: 'Outline / Stroke Color',
                      initialColor: txtL.strokeColor,
                      onPicked: (c) {
                        _pushUndo('Outline Color');
                        _set(() {
                          txtL.strokeColor = c;
                          if (txtL.strokeWidth < 0.5) {
                            txtL.strokeWidth = 3.0;
                          }
                          _statusText =
                              'Outline Color: ${ColorUtils.toHex(c)} (${txtL.strokeWidth.round()}px)';
                        });
                        _scheduleCanvasTick();
                      },
                    ),
                    borderRadius: BorderRadius.circular(5),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      decoration: BoxDecoration(
                        color: _proBgHeader,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 17,
                            height: 17,
                            decoration: BoxDecoration(
                              color: txtL.strokeColor,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(color: Colors.white54),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              ColorUtils.toHex(txtL.strokeColor).toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 9.8,
                                fontFamily: 'Consolas',
                                color: _proText,
                              ),
                            ),
                          ),
                          const Icon(Icons.border_color_rounded,
                              size: 12.5, color: _proTextMuted),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        // 1-Click Quick Text Color Swatches
        Row(
          children: [
            for (final sw in const [
              Color(0xFFFFFFFF),
              Color(0xFF000000),
              Color(0xFF981919),
              Color(0xFFEF4444),
              Color(0xFFFACC15),
              Color(0xFF22C55E),
              Color(0xFF06B6D4),
              Color(0xFF3B82F6),
              Color(0xFFA855F7),
              Color(0xFFF97316),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: InkWell(
                    onTap: () {
                      _pushUndo('Text Color');
                      _set(() {
                        txtL.textColor = sw;
                        txtL.textHasGradient = false;
                        _activeColor = sw;
                        _statusText = 'Text Color: ${ColorUtils.toHex(sw)}';
                      });
                      _scheduleCanvasTick();
                    },
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      height: 17,
                      decoration: BoxDecoration(
                        color: sw,
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                          color: txtL.textColor.value == sw.value
                              ? _proAccentLight
                              : Colors.white30,
                          width: txtL.textColor.value == sw.value ? 1.8 : 0.8,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        _miniSlider(
          'Outline',
          txtL.strokeWidth,
          0,
          28,
          (v) => _set(() => txtL.strokeWidth = v),
          suffix: 'px',
        ),

        // DOUBLE OUTLINE (2nd Outer Stroke for Urdu & YouTube Thumbnails!)
        StudioCompactToggle(
          label: '2nd Outer Outline (Double Border)',
          value: txtL.textOuterStrokeEnabled,
          activeColor: const Color(0xFFFACC15),
          onChanged: (v) {
            _pushUndo('Toggle 2nd Outer Outline');
            _set(() {
              txtL.textOuterStrokeEnabled = v;
              if (v && txtL.strokeWidth < 1.0) {
                txtL.strokeWidth = 5.0;
              }
            });
            _scheduleCanvasTick();
          },
        ),
        if (txtL.textOuterStrokeEnabled)
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFFACC15).withAlpha(110)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioColorSwatchButton(
                  label: '2nd Outer Color',
                  color: txtL.textOuterStrokeColor,
                  onColorPicked: (c) {
                    _pushUndo('2nd Outer Outline Color');
                    _set(() => txtL.textOuterStrokeColor = c);
                    _scheduleCanvasTick();
                  },
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Outer Size',
                  txtL.textOuterStrokeWidth,
                  0.5,
                  32,
                  (v) {
                    _set(() => txtL.textOuterStrokeWidth = v);
                    _scheduleCanvasTick();
                  },
                  suffix: 'px',
                  activeColor: const Color(0xFFFACC15),
                ),
              ],
            ),
          ),

        // Gradient Text Fill (Toggle + 2 Colors + Angle)
        StudioCompactToggle(
          label: 'Gradient Text Fill',
          value: txtL.textHasGradient,
          activeColor: const Color(0xFFF59E0B),
          onChanged: (v) { _pushUndo('Toggle Text Gradient'); _set(() => txtL.textHasGradient = v); },
        ),
        if (txtL.textHasGradient) ...[
          const SizedBox(height: 4),
          _buildProMultiStopGradientEditor(
            colors: txtL.textGradColors.length >= 2
                ? txtL.textGradColors
                : [txtL.textGradColor1, txtL.textGradColor2],
            stops: txtL.textGradStops.length ==
                    (txtL.textGradColors.length >= 2
                        ? txtL.textGradColors.length
                        : 2)
                ? txtL.textGradStops
                : const [0.0, 1.0],
            style: txtL.textGradStyle,
            reverse: txtL.textGradReverse,
            angleDeg: txtL.textGradAngleDeg,
            selectedStopIdx: _selectedTextGradStopIdx,
            showDiamondStyle: false,
            defaultAngleDeg: 90.0,
            onSelectStop: (idx) => _set(() => _selectedTextGradStopIdx = idx),
            onStopsChanged: (nc, ns) {
              _pushUndo('Text Gradient Stops');
              _set(() {
                txtL.textGradColors = List<Color>.from(nc);
                txtL.textGradStops = List<double>.from(ns);
                txtL.textGradColor1 = nc.first;
                txtL.textGradColor2 = nc.last;
              });
              _scheduleCanvasTick();
            },
            onStyleChanged: (st) {
              _pushUndo('Text Gradient Style');
              _set(() => txtL.textGradStyle = st);
              _scheduleCanvasTick();
            },
            onReverseChanged: (rev) {
              _pushUndo('Reverse Text Gradient');
              _set(() => txtL.textGradReverse = rev);
              _scheduleCanvasTick();
            },
            onAngleChanged: (deg) {
              _set(() => txtL.textGradAngleDeg = deg);
              _scheduleCanvasTick();
            },
            onApplyPreset: (gp) {
              _pushUndo('Text Gradient: ${gp.name}');
              _set(() {
                txtL.textGradColors = List<Color>.from(gp.colors);
                txtL.textGradStops = List<double>.from(gp.stops);
                txtL.textGradColor1 = gp.colors.first;
                txtL.textGradColor2 = gp.colors.last;
                txtL.textGradStyle = gp.style == 'diamond' ? 'radial' : gp.style;
                _selectedTextGradStopIdx = 0;
              });
              _scheduleCanvasTick();
            },
            onResetGradient: () {
              _pushUndo('Reset Text Gradient');
              _set(() {
                txtL.textGradColors = [
                  const Color(0xFFFACC15),
                  const Color(0xFFF97316),
                ];
                txtL.textGradStops = [0.0, 1.0];
                txtL.textGradColor1 = const Color(0xFFFACC15);
                txtL.textGradColor2 = const Color(0xFFF97316);
                txtL.textGradStyle = 'linear';
                txtL.textGradReverse = false;
                txtL.textGradAngleDeg = 90.0;
                _selectedTextGradStopIdx = 0;
              });
              _scheduleCanvasTick();
            },
          ),
        ],

        // OUTER GLOW (Color + Blur + Opacity + Intensity 1x/2x/3x!)
        StudioCompactToggle(
          label: 'Outer Glow',
          value: txtL.textGlowEnabled,
          activeColor: const Color(0xFF22D3EE),
          onChanged: (v) { _pushUndo('Toggle Outer Glow'); _set(() => txtL.textGlowEnabled = v); },
        ),
        if (txtL.textGlowEnabled) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: txtL.textGlowColor.withAlpha(115)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Glow Color',
                        color: txtL.textGlowColor,
                        onColorPicked: (c) =>
                            _set(() => txtL.textGlowColor = c),
                      ),
                    ),
                    const SizedBox(width: 6),
                    for (final pass in const [1, 2, 3])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: () =>
                              _set(() => txtL.textGlowPasses = pass),
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 4),
                            decoration: BoxDecoration(
                              color: txtL.textGlowPasses == pass
                                  ? const Color(0xFF22D3EE).withAlpha(60)
                                  : th.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: txtL.textGlowPasses == pass
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Text(
                              '${pass}x',
                              style: const TextStyle(
                                  fontSize: 9.2,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Glow Blur',
                  txtL.textGlowBlur,
                  0,
                  80,
                  (v) => _set(() => txtL.textGlowBlur = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF22D3EE),
                ),
                _miniSlider(
                  'Glow Opac',
                  txtL.textGlowOpacity,
                  0.05,
                  1.0,
                  (v) => _set(() => txtL.textGlowOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFF22D3EE),
                ),
              ],
            ),
          ),
        ],

        // DROP SHADOW (Color + Blur + Opacity + Offset X / Y!)
        StudioCompactToggle(
          label: 'Drop Shadow',
          value: txtL.dropShadowEnabled,
          activeColor: const Color(0xFFA855F7),
          onChanged: (v) { _pushUndo('Toggle Drop Shadow'); _set(() => txtL.dropShadowEnabled = v); },
        ),
        if (txtL.dropShadowEnabled) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 5),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: const Color(0xFFA855F7).withAlpha(110)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioColorSwatchButton(
                  label: 'Shadow Color',
                  color: txtL.dropShadowColor,
                  onColorPicked: (c) =>
                      _set(() => txtL.dropShadowColor = c),
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'Shad Blur',
                  txtL.dropShadowBlur,
                  0,
                  80,
                  (v) => _set(() => txtL.dropShadowBlur = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Shad Opac',
                  txtL.dropShadowOpacity,
                  0.05,
                  1.0,
                  (v) => _set(() => txtL.dropShadowOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Offset X',
                  txtL.dropShadowOffsetX,
                  -60,
                  60,
                  (v) => _set(() => txtL.dropShadowOffsetX = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
                _miniSlider(
                  'Offset Y',
                  txtL.dropShadowOffsetY,
                  -60,
                  60,
                  (v) => _set(() => txtL.dropShadowOffsetY = v),
                  suffix: 'px',
                  activeColor: const Color(0xFFA855F7),
                ),
              ],
            ),
          ),
        ],

        // BACKGROUND BOX (Color + Opacity + Radius)
        StudioCompactToggle(
          label: 'Background Pill / Box',
          value: txtL.textHasBg,
          activeColor: const Color(0xFF10B981),
          onChanged: (v) { _pushUndo('Toggle Text Background'); _set(() => txtL.textHasBg = v); },
        ),
        if (txtL.textHasBg) ...[
          Container(
            padding: const EdgeInsets.all(6),
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(
              color: th.bgSurface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                  color: const Color(0xFF10B981).withAlpha(105)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioColorSwatchButton(
                  label: 'BG Color',
                  color: txtL.textBgColor,
                  onColorPicked: (c) { _pushUndo('Text BG Color'); _set(() => txtL.textBgColor = c); },
                ),
                const SizedBox(height: 4),
                _miniSlider(
                  'BG Opac',
                  txtL.textBgOpacity,
                  0.05,
                  1.0,
                  (v) => _set(() => txtL.textBgOpacity = v),
                  suffix: '%',
                  activeColor: const Color(0xFF10B981),
                ),
                _miniSlider(
                  'BG Radius',
                  txtL.textBgRadius,
                  0,
                  48,
                  (v) => _set(() => txtL.textBgRadius = v),
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
                _miniSlider(
                  'Ribbon Slant',
                  txtL.textBgSkew,
                  -0.45,
                  0.45,
                  (v) {
                    _set(() => txtL.textBgSkew = v);
                    _scheduleCanvasTick();
                  },
                  activeColor: const Color(0xFF10B981),
                ),
                _miniSlider(
                  'Pad X',
                  txtL.textBgPadX,
                  4,
                  80,
                  (v) {
                    _set(() => txtL.textBgPadX = v);
                    _scheduleCanvasTick();
                  },
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
                _miniSlider(
                  'Pad Y',
                  txtL.textBgPadY,
                  2,
                  56,
                  (v) {
                    _set(() => txtL.textBgPadY = v);
                    _scheduleCanvasTick();
                  },
                  suffix: 'px',
                  activeColor: const Color(0xFF10B981),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// Dedicated Right-Sidebar Tab: 160+ Editable Text Styles Library + Auto-Open Live Style Inspector!
  Widget _buildRightTextStylesTab(StudioThemePalette th) {
    final sel = _selectedLayer;
    final txtL = (sel != null && sel.type == 'text') ? sel : null;

    final q = _styleSearchQuery.trim().toLowerCase();
    final filtered = PsTextStyleLibrary.allStyles.where((s) {
      if (_styleCategoryFilter != 'all' && s.category != _styleCategoryFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.category.toLowerCase().contains(q) ||
          s.sampleText.toLowerCase().contains(q);
    }).toList();

    PsTextStylePreset? activePreset;
    if (txtL?.appliedTextStyleId != null) {
      activePreset = PsTextStyleLibrary.allStyles
          .where((e) => e.id == txtL!.appliedTextStyleId)
          .firstOrNull;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. AUTO-OPENING LIVE EDITABLE STYLE PROPERTIES INSPECTOR (Font, Size, Glow, Shadow, Stroke, Gradient, Opacity!)
        if (txtL != null) ...[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                  color: const Color(0xFFF59E0B).withAlpha(140)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => _set(
                      () => _showStyleLiveEditor = !_showStyleLiveEditor),
                  child: Row(
                    children: [
                      const Icon(Icons.tune_rounded,
                          size: 14, color: Color(0xFFFACC15)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          activePreset != null
                              ? 'EDIT: ${activePreset.name.toUpperCase()}'
                              : 'ACTIVE TEXT STYLE PROPERTIES',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.3,
                            color: _proText,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () => _set(() => _rightPanelTab = 0),
                        child: const Text(
                          'Full Props',
                          style: TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF22D3EE)),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _showStyleLiveEditor
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 16,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                ),
                if (_showStyleLiveEditor) ...[
                  const SizedBox(height: 6),
                  // Quick Text Edit + Font Selector + Size
                  TextField(
                    controller: _textEditCtrl,
                    focusNode: _textEditFocusNode,
                    maxLines: 2,
                    minLines: 1,
                    textDirection:
                        txtL.isRtl ? TextDirection.rtl : TextDirection.ltr,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      labelText: 'Text (EN / Urdu)',
                      isDense: true,
                    ),
                    onChanged: (v) {
                      _pushDebouncedTextUndo('Edit Text');
                      _set(() {
                        txtL.text = v;
                        txtL.name = v.trim().isEmpty
                            ? 'Text'
                            : (v.trim().length > 20
                                ? '${v.trim().substring(0, 19)}…'
                                : v.trim());
                        if (RegExp(r'[\u0600-\u06FF]').hasMatch(v)) {
                          txtL.isRtl = true;
                        } else if (RegExp(r'[A-Za-z]').hasMatch(v)) {
                          txtL.isRtl = false;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: _openSystemFontsDialog,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            decoration: BoxDecoration(
                              color: th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE).withAlpha(110)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.font_download_rounded,
                                    size: 12.5, color: Color(0xFF22D3EE)),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    txtL.fontDisplayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 10.2,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white),
                                  ),
                                ),
                                const Icon(Icons.arrow_drop_down_rounded,
                                    size: 15, color: Colors.white70),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      OutlinedButton(
                        onPressed: _openAppStudioFontPicker,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                        ),
                        child: const Text('Pro',
                            style: TextStyle(fontSize: 9.2)),
                      ),
                      const SizedBox(width: 3),
                      OutlinedButton(
                        onPressed: _pickCustomFontFile,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 26),
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                        ),
                        child: const Text('+.TTF',
                            style: TextStyle(fontSize: 9)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  _miniSlider(
                    'Size',
                    txtL.fontSize.clamp(8.0, 4000.0),
                    8,
                    4000,
                    (v) => _set(() => txtL.fontSize = v),
                    suffix: 'px',
                  ),
                  _buildTextEffectsEditorControls(txtL, th),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ] else ...[
          Container(
            padding: const EdgeInsets.all(7),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: _proBorder),
            ),
            child: const Text(
              'Click ANY of the 160 styles below to create & style a Text Layer — its live Glow, Shadow, Stroke & Font sliders will open here immediately!',
              style: TextStyle(fontSize: 9.6, color: Color(0xFFBAE6FD)),
            ),
          ),
        ],

        // 2. SEARCH + CATEGORY FILTER CHIPS (160 Styles!)
        Row(
          children: [
            const Icon(Icons.style_rounded,
                size: 14, color: Color(0xFFFACC15)),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                'TEXT STYLES LIBRARY (${filtered.length} / ${PsTextStyleLibrary.allStyles.length})',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.4,
                  color: _proText,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        TextField(
          controller: _styleSearchCtrl,
          focusNode: _styleSearchFocusNode,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search 160 styles (Urdu, Gold, Neon, YouTube, Sale...)',
            hintStyle: const TextStyle(fontSize: 10, color: Colors.white38),
            prefixIcon: const Icon(Icons.search_rounded, size: 15),
            suffixIcon: _styleSearchQuery.isNotEmpty
                ? InkWell(
                    onTap: () {
                      _styleSearchCtrl.clear();
                      _set(() => _styleSearchQuery = '');
                    },
                    child: const Icon(Icons.close_rounded, size: 14),
                  )
                : null,
          ),
          onChanged: (v) => _set(() => _styleSearchQuery = v),
        ),
        const SizedBox(height: 6),

        // Category Chips
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final cat in PsTextStyleLibrary.categories)
              InkWell(
                onTap: () => _set(() => _styleCategoryFilter = cat.id),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _styleCategoryFilter == cat.id
                        ? const Color(0xFFF59E0B).withAlpha(65)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _styleCategoryFilter == cat.id
                          ? const Color(0xFFFACC15)
                          : th.border,
                    ),
                  ),
                  child: Text(
                    cat.label,
                    style: TextStyle(
                      fontSize: 9.2,
                      fontWeight: _styleCategoryFilter == cat.id
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: _styleCategoryFilter == cat.id
                          ? const Color(0xFFFEF08A)
                          : Colors.white70,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // 3. 2-COLUMN LIVE VISUAL PREVIEW GRID OF ALL 160 TEXT STYLES!
        if (filtered.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Center(
              child: Text(
                'No matching text styles found.',
                style: TextStyle(fontSize: 10.5, color: Colors.white54),
              ),
            ),
          )
        else
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 1.82,
            ),
            itemCount: filtered.length,
            itemBuilder: (_, idx) {
              final st = filtered[idx];
              final isSelected = txtL?.appliedTextStyleId == st.id;
              final previewShadows = <Shadow>[
                if (st.glowEnabled)
                  Shadow(
                    color: st.glowColor.withOpacity(st.glowOpacity.clamp(0.0, 1.0)),
                    blurRadius: (st.glowBlur * 0.55).clamp(4.0, 20.0),
                  ),
                if (st.glowEnabled && st.glowPasses >= 2)
                  Shadow(
                    color: st.glowColor
                        .withOpacity((st.glowOpacity * 0.85).clamp(0.0, 1.0)),
                    blurRadius: (st.glowBlur * 0.30).clamp(2.0, 12.0),
                  ),
                if (st.dropShadowEnabled)
                  Shadow(
                    color: st.dropShadowColor
                        .withOpacity((st.dropShadowOpacity * 0.9).clamp(0.0, 1.0)),
                    offset: Offset(
                      (st.dropShadowOffsetX * 0.25).clamp(-3.0, 3.0),
                      (st.dropShadowOffsetY * 0.25).clamp(-3.0, 4.0),
                    ),
                    blurRadius: (st.dropShadowBlur * 0.35).clamp(2.0, 10.0),
                  ),
                if (st.strokeWidth > 0.5) ...[
                  Shadow(color: st.strokeColor, offset: const Offset(-1.1, -1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(1.1, -1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(-1.1, 1.1)),
                  Shadow(color: st.strokeColor, offset: const Offset(1.1, 1.1)),
                ],
              ];

              final previewTextWidget = Text(
                st.sampleText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textDirection: st.isRtl ? TextDirection.rtl : TextDirection.ltr,
                style: TextStyle(
                  fontSize: st.isRtl ? 12.5 : 12.2,
                  fontWeight: st.fontWeightVal >= 700
                      ? FontWeight.w900
                      : (st.fontWeightVal >= 500
                          ? FontWeight.w600
                          : FontWeight.w400),
                  fontStyle:
                      st.isItalic ? FontStyle.italic : FontStyle.normal,
                  letterSpacing: st.isRtl
                      ? 0
                      : (st.letterSpacing * 0.22).clamp(0.0, 2.2),
                  color: st.hasGradient ? Colors.white : st.textColor,
                  shadows: previewShadows,
                ),
              );

              return InkWell(
                onTap: () => _applyTextStylePreset(st),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(6, 5, 6, 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E1422),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isSelected
                          ? const Color(0xFFFACC15)
                          : th.border,
                      width: isSelected ? 1.8 : 0.9,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Center(
                          child: Container(
                            padding: st.textHasBg
                                ? const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 3)
                                : EdgeInsets.zero,
                            decoration: st.textHasBg
                                ? BoxDecoration(
                                    color: st.textBgColor
                                        .withOpacity(st.textBgOpacity),
                                    borderRadius: BorderRadius.circular(
                                        (st.textBgRadius * 0.45)
                                            .clamp(2.0, 12.0)),
                                  )
                                : null,
                            child: st.hasGradient
                                ? ShaderMask(
                                    blendMode: BlendMode.srcIn,
                                    shaderCallback: (bounds) => LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [st.gradColor1, st.gradColor2],
                                    ).createShader(bounds),
                                    child: previewTextWidget,
                                  )
                                : previewTextWidget,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              st.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 8.6,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: isSelected
                                    ? const Color(0xFFFDE68A)
                                    : Colors.white60,
                              ),
                            ),
                          ),
                          if (st.glowEnabled)
                            const Icon(Icons.flare_rounded,
                                size: 9.5, color: Color(0xFF22D3EE)),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildVerticalPanelSplitter({
    required ValueChanged<double> onDelta,
    required StudioThemePalette th,
  }) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => onDelta(d.delta.dx),
        child: Container(
          width: 4,
          color: th.border,
        ),
      ),
    );
  }

  /// Photoshop-Style Right Workspace:
  /// - Collapsible & Resizable Properties/Styles/AI Panel opens ALONGSIDE Layers
  /// - Vertical Photoshop Dock Strip lets you toggle any panel in 1 click
  /// - Standalone Full-Height Layers Panel sits independently on the far right!
  /// Photoshop-Style Clean Pro Right Workspace:
  /// - Uniform Neutral Dark Theme (no rainbow neon borders or giant uneven chips!)
  /// - Resizable Properties Panel alongside Standalone Full-Height Layers Panel
  /// - Clean Vertical Monochrome Panel Dock Strip
  Widget _buildRightSidebar(StudioThemePalette th) {
    Widget tabBtn(int idx, String label) {
      final active = _rightPanelTab == idx;
      return Expanded(
        child: InkWell(
          onTap: () => _set(() {
            _rightPanelTab = idx;
            _showPropsPanel = true;
          }),
          child: Container(
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: active ? _proAccent : Colors.transparent,
                  width: 2.0,
                ),
              ),
            ),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.0,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? _proText : _proTextMuted,
              ),
            ),
          ),
        ),
      );
    }

    Widget dockIconBtn({
      required IconData icon,
      required String tip,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(5),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: active ? _proAccent.withAlpha(42) : Colors.transparent,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: active ? _proAccent : Colors.transparent,
                ),
              ),
              child: Icon(
                icon,
                size: 15,
                color: active ? _proAccentLight : _proTextMuted,
              ),
            ),
          ),
        ),
      );
    }

    // Scoped Pro Dark Theme so ALL buttons, inputs, dividers, and chips inside Properties stay crisp & uniform!
    final baseTheme = Theme.of(context);
    final proPanelTheme = baseTheme.copyWith(
      dividerTheme: const DividerThemeData(
        color: _proBorderSubtle,
        thickness: 1.0,
        space: 12,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: _proAccent,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(0, 29),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          textStyle: const TextStyle(fontSize: 10.2, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: _proBgControl,
          foregroundColor: _proText,
          side: const BorderSide(color: _proBorder),
          minimumSize: const Size(0, 27),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          textStyle: const TextStyle(fontSize: 9.8, fontWeight: FontWeight.w500),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        ),
      ),
      chipTheme: baseTheme.chipTheme.copyWith(
        backgroundColor: _proBgControl,
        selectedColor: _proAccent.withAlpha(55),
        side: const BorderSide(color: _proBorder),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
        labelPadding: const EdgeInsets.symmetric(horizontal: 2),
        labelStyle: const TextStyle(fontSize: 9.8, color: _proText),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        showCheckmark: false,
      ),
      inputDecorationTheme: baseTheme.inputDecorationTheme.copyWith(
        filled: true,
        fillColor: _proBgHeader,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        labelStyle: const TextStyle(fontSize: 10, color: _proTextMuted),
        hintStyle: const TextStyle(fontSize: 10, color: _proTextDim),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(5),
          borderSide: const BorderSide(color: _proAccent, width: 1.2),
        ),
      ),
    );

    return Theme(
      data: proPanelTheme,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. SIDE-BY-SIDE PROPERTIES / STYLES / AI / CUTOUT / COLOR / BATCH PANEL
          if (_showPropsPanel) ...[
            _buildVerticalPanelSplitter(
              th: th,
              onDelta: (dx) => _set(() {
                _propsPanelWidth = (_propsPanelWidth - dx).clamp(256.0, 480.0);
              }),
            ),
            Container(
              width: _propsPanelWidth,
              decoration: const BoxDecoration(
                color: _proBgPanel,
                border: Border(right: BorderSide(color: _proBorder)),
              ),
              child: Column(
                children: [
                  Container(
                    height: 34,
                    padding: const EdgeInsets.only(left: 4, right: 4),
                    decoration: const BoxDecoration(
                      color: _proBgHeader,
                      border: Border(bottom: BorderSide(color: _proBorder)),
                    ),
                    child: Row(
                      children: [
                        tabBtn(0, 'Props'),
                        tabBtn(1, 'Styles'),
                        tabBtn(2, 'AI'),
                        tabBtn(6, 'Stock'),
                        tabBtn(3, 'Cut'),
                        tabBtn(4, 'Color'),
                        tabBtn(5, 'Batch'),
                        Tooltip(
                          message: 'Collapse Properties Panel',
                          child: InkWell(
                            onTap: () =>
                                _set(() => _showPropsPanel = false),
                            borderRadius: BorderRadius.circular(4),
                            child: const Padding(
                              padding: EdgeInsets.all(3),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 15,
                                color: _proTextMuted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: _rightPropsScrollCtrl,
                      padding: const EdgeInsets.all(10),
                      child: _rightPanelTab == 0
                          ? _buildRightToolsTab(th)
                          : _rightPanelTab == 1
                              ? _buildRightTextStylesTab(th)
                              : _rightPanelTab == 2
                                  ? _buildRightAiStudioTab(th)
                                  : _rightPanelTab == 3
                                      ? _buildRightCutoutTab(th)
                                      : _rightPanelTab == 4
                                          ? _buildRightColorTab(th)
                                          : _rightPanelTab == 6
                                              ? ImageStudioStockPanel(
                                                  scrollController:
                                                      _rightPropsScrollCtrl,
                                                  onAddToCanvas: (localPath) =>
                                                      _importImageFileAsLayer(
                                                    localPath,
                                                    matchCanvasIfEmpty: false,
                                                  ),
                                                  onStatus: _setStatus,
                                                )
                                              : _buildRightBatchAndExportTab(th),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 2. MONOCHROME PHOTOSHOP VERTICAL PANEL DOCK STRIP
          Container(
            width: 36,
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(left: BorderSide(color: _proBorder)),
            ),
            child: Column(
              children: [
                dockIconBtn(
                  icon: Icons.tune_rounded,
                  tip: 'Properties',
                  active: _showPropsPanel && _rightPanelTab == 0,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 0) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 0;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.style_outlined,
                  tip: 'Text Styles (160)',
                  active: _showPropsPanel && _rightPanelTab == 1,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 1) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 1;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.auto_awesome_outlined,
                  tip: 'AI Image Studio',
                  active: _showPropsPanel && _rightPanelTab == 2,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 2) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 2;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.photo_library_outlined,
                  tip: 'Free Stock Photos, PNGs & Icons',
                  active: _showPropsPanel && _rightPanelTab == 6,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 6) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 6;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.masks_outlined,
                  tip: 'Cutout & Mask',
                  active: _showPropsPanel && _rightPanelTab == 3,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 3) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 3;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.palette_outlined,
                  tip: 'Color & LUTs',
                  active: _showPropsPanel && _rightPanelTab == 4,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 4) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 4;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                dockIconBtn(
                  icon: Icons.dynamic_feed_outlined,
                  tip: 'Batch & Export',
                  active: _showPropsPanel && _rightPanelTab == 5,
                  onTap: () => _set(() {
                    if (_showPropsPanel && _rightPanelTab == 5) {
                      _showPropsPanel = false;
                    } else {
                      _rightPanelTab = 5;
                      _showPropsPanel = true;
                    }
                  }),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: Divider(height: 1),
                ),
                dockIconBtn(
                  icon: Icons.layers_outlined,
                  tip: 'Toggle Layers Panel',
                  active: _showLayersPanel,
                  onTap: () =>
                      _set(() => _showLayersPanel = !_showLayersPanel),
                ),
              ],
            ),
          ),

          // 3. STANDALONE FULL-HEIGHT PHOTOSHOP LAYERS PANEL
          if (_showLayersPanel) ...[
            _buildVerticalPanelSplitter(
              th: th,
              onDelta: (dx) => _set(() {
                _layersPanelWidth =
                    (_layersPanelWidth - dx).clamp(175.0, 440.0);
              }),
            ),
            _buildPhotoshopLayersPanel(th),
          ],
        ],
      ),
    );
  }

}

/// Photoshop-Style Interactive Multi-Stop Gradient Bar:
/// - Click the gradient strip to add a new color pin
/// - Drag any pin Left / Right to adjust position (0%..100%)
/// - Drag any pin Downward (or far Upward) off the bar to delete it (Photoshop style!)
/// - Click a pin to select & reveal an instant red `×` delete badge; click again or right-click for pin menu
class _PsInteractiveGradientStopsBar extends StatefulWidget {
  final List<Color> colors;
  final List<double> stops;
  final List<Color> previewColors;
  final List<double> previewStops;
  final bool reverse;
  final int selectedStopIdx;
  final ValueChanged<int> onSelectStop;
  final ValueChanged<double> onAddStopAt;
  final void Function(int index, double nextStop) onMoveStop;
  final ValueChanged<int> onDeleteStop;
  final ValueChanged<int> onDuplicateStop;
  final ValueChanged<int> onPickStopColor;

  const _PsInteractiveGradientStopsBar({
    required this.colors,
    required this.stops,
    required this.previewColors,
    required this.previewStops,
    required this.reverse,
    required this.selectedStopIdx,
    required this.onSelectStop,
    required this.onAddStopAt,
    required this.onMoveStop,
    required this.onDeleteStop,
    required this.onDuplicateStop,
    required this.onPickStopColor,
  });

  @override
  State<_PsInteractiveGradientStopsBar> createState() =>
      _PsInteractiveGradientStopsBarState();
}

class _PsInteractiveGradientStopsBarState
    extends State<_PsInteractiveGradientStopsBar> {
  static const double _deletePullDownPx = 18.0;
  static const double _deletePullUpPx = -24.0;

  int? _draggingIdx;
  double _dragDy = 0.0;
  int? _hoveredIdx;

  bool get _canDelete => widget.colors.length > 2;

  bool _isInDeleteZone(double dy) =>
      _canDelete && (dy >= _deletePullDownPx || dy <= _deletePullUpPx);

  Future<void> _openPinContextMenu(
    BuildContext context,
    Offset globalPos,
    int idx,
  ) async {
    if (idx < 0 || idx >= widget.colors.length) return;
    widget.onSelectStop(idx);
    final overlay =
        Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final pct = (widget.stops[idx] * 100).round();
    final action = await showMenu<String>(
      context: context,
      color: _proBgCard,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(7),
        side: const BorderSide(color: _proBorder),
      ),
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPos.dx, globalPos.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'color',
          height: 30,
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: widget.colors[idx],
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white70),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                'Change Pin #${idx + 1} Color ($pct%)...',
                style: const TextStyle(fontSize: 10.5, color: _proText),
              ),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'duplicate',
          height: 30,
          child: Row(
            children: [
              const Icon(Icons.copy_rounded, size: 13, color: _proAccentLight),
              const SizedBox(width: 7),
              Text(
                'Duplicate Pin #${idx + 1}',
                style: const TextStyle(fontSize: 10.5, color: _proText),
              ),
            ],
          ),
        ),
        if (_canDelete) ...[
          const PopupMenuDivider(height: 6),
          PopupMenuItem<String>(
            value: 'delete',
            height: 30,
            child: Row(
              children: [
                const Icon(Icons.delete_outline_rounded,
                    size: 14, color: _proDanger),
                const SizedBox(width: 7),
                Text(
                  'Delete Pin #${idx + 1}',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: _proDanger,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
    if (!mounted || action == null) return;
    if (action == 'delete' && _canDelete) {
      widget.onDeleteStop(idx);
    } else if (action == 'color') {
      widget.onPickStopColor(idx);
    } else if (action == 'duplicate') {
      widget.onDuplicateStop(idx);
    }
  }

  ({List<Color> colors, List<double> stops}) _activeBarGradient() {
    final dIdx = _draggingIdx;
    if (dIdx != null &&
        dIdx >= 0 &&
        dIdx < widget.colors.length &&
        _isInDeleteZone(_dragDy) &&
        widget.colors.length > 2) {
      final rem = <({Color c, double s})>[];
      for (int i = 0; i < widget.colors.length; i++) {
        if (i == dIdx) continue;
        rem.add((c: widget.colors[i], s: widget.stops[i].clamp(0.0, 1.0)));
      }
      rem.sort((a, b) => a.s.compareTo(b.s));
      if (rem.length >= 2) {
        final cols = widget.reverse
            ? rem.map((e) => e.c).toList().reversed.toList()
            : rem.map((e) => e.c).toList();
        final stps = widget.reverse
            ? rem
                .map((e) => (1.0 - e.s).clamp(0.0, 1.0))
                .toList()
                .reversed
                .toList()
            : rem.map((e) => e.s).toList();
        return (colors: cols, stops: stps);
      }
    }
    return (colors: widget.previewColors, stops: widget.previewStops);
  }

  @override
  Widget build(BuildContext context) {
    final activeDrag = _draggingIdx;
    final deletingNow = activeDrag != null && _isInDeleteZone(_dragDy);
    final grad = _activeBarGradient();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 46,
          child: LayoutBuilder(
            builder: (barCtx, box) {
              final barW = math.max(40.0, box.maxWidth);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // 1. Clickable Gradient Strip ONLY (top 20px) — clicking pins below never spawns accidental stops!
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 2,
                    height: 20,
                    child: Tooltip(
                      message: 'Click anywhere on bar to add a new color pin',
                      waitDuration: const Duration(milliseconds: 500),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.copy,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) {
                            final rawFrac =
                                (d.localPosition.dx / barW).clamp(0.0, 1.0);
                            final pos =
                                widget.reverse ? (1.0 - rawFrac) : rawFrac;
                            widget.onAddStopAt(pos.clamp(0.0, 1.0));
                          },
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: deletingNow
                                    ? _proDanger.withAlpha(200)
                                    : Colors.white38,
                              ),
                              gradient: LinearGradient(
                                colors: grad.colors,
                                stops: grad.stops,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  // 2. Draggable & Deletable Photoshop Color Pins
                  for (int i = 0; i < widget.colors.length; i++)
                    Builder(
                      builder: (pinCtx) {
                        final isSelected = widget.selectedStopIdx == i;
                        final isHovered = _hoveredIdx == i;
                        final isDraggingThis = _draggingIdx == i;
                        final willDeleteThis =
                            isDraggingThis && _isInDeleteZone(_dragDy);
                        final double visFrac = widget.reverse
                            ? (1.0 - widget.stops[i])
                            : widget.stops[i];
                        final double leftPx = (visFrac * barW - 13.0)
                            .clamp(0.0, math.max<double>(0.0, barW - 26.0))
                            .toDouble();
                        final double topPx = 19.0 +
                            (isDraggingThis
                                ? _dragDy.clamp(-16.0, 22.0).toDouble()
                                : 0.0);
                        final showQuickDeleteBadge = _canDelete &&
                            !isDraggingThis &&
                            (isSelected || isHovered);

                        return Positioned(
                          left: leftPx,
                          top: topPx,
                          child: MouseRegion(
                            cursor: willDeleteThis
                                ? SystemMouseCursors.forbidden
                                : SystemMouseCursors.grab,
                            onEnter: (_) => setState(() => _hoveredIdx = i),
                            onExit: (_) {
                              if (_hoveredIdx == i) {
                                setState(() => _hoveredIdx = null);
                              }
                            },
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapUp: (d) {
                                if (isSelected) {
                                  _openPinContextMenu(
                                      pinCtx, d.globalPosition, i);
                                } else {
                                  widget.onSelectStop(i);
                                }
                              },
                              onSecondaryTapUp: (d) => _openPinContextMenu(
                                  pinCtx, d.globalPosition, i),
                              onPanStart: (_) {
                                widget.onSelectStop(i);
                                setState(() {
                                  _draggingIdx = i;
                                  _dragDy = 0.0;
                                });
                              },
                              onPanUpdate: (d) {
                                setState(() {
                                  _draggingIdx = i;
                                  _dragDy += d.delta.dy;
                                });
                                if (!_isInDeleteZone(_dragDy) &&
                                    d.delta.dx.abs() > 0.01 &&
                                    i < widget.stops.length) {
                                  final deltaFrac = d.delta.dx / barW;
                                  final nextPos = (widget.stops[i] +
                                          (widget.reverse
                                              ? -deltaFrac
                                              : deltaFrac))
                                      .clamp(0.0, 1.0);
                                  widget.onMoveStop(i, nextPos);
                                }
                              },
                              onPanEnd: (_) {
                                final shouldRemove = _isInDeleteZone(_dragDy);
                                setState(() {
                                  _draggingIdx = null;
                                  _dragDy = 0.0;
                                });
                                if (shouldRemove) {
                                  widget.onDeleteStop(i);
                                }
                              },
                              onPanCancel: () {
                                setState(() {
                                  _draggingIdx = null;
                                  _dragDy = 0.0;
                                });
                              },
                              child: SizedBox(
                                width: 26,
                                height: 26,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.topCenter,
                                  children: [
                                    // Top pointer indicator triangle/stem pointing to exact gradient stop
                                    Positioned(
                                      top: 0,
                                      child: Container(
                                        width: 5,
                                        height: 5,
                                        transformAlignment: Alignment.center,
                                        transform: Matrix4.rotationZ(
                                            math.pi / 4.0),
                                        decoration: BoxDecoration(
                                          color: willDeleteThis
                                              ? _proDanger
                                              : (isSelected
                                                  ? _proAccentLight
                                                  : Colors.white),
                                        ),
                                      ),
                                    ),
                                    // Main Circular Color Pin Swatch
                                    Positioned(
                                      top: 3,
                                      child: Opacity(
                                        opacity: willDeleteThis ? 0.85 : 1.0,
                                        child: Container(
                                          width: 17,
                                          height: 17,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: willDeleteThis
                                                ? _proDanger
                                                : widget.colors[i],
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: willDeleteThis
                                                  ? Colors.white
                                                  : (isSelected
                                                      ? _proAccentLight
                                                      : Colors.white),
                                              width: isSelected ? 2.4 : 1.4,
                                            ),
                                            boxShadow: const [
                                              BoxShadow(
                                                color: Colors.black87,
                                                blurRadius: 3.5,
                                              ),
                                            ],
                                          ),
                                          child: willDeleteThis
                                              ? const Icon(
                                                  Icons.close_rounded,
                                                  size: 11,
                                                  color: Colors.white,
                                                )
                                              : null,
                                        ),
                                      ),
                                    ),
                                    // Instant 1-Click `×` Delete Badge directly on Selected / Hovered Pin!
                                    if (showQuickDeleteBadge)
                                      Positioned(
                                        right: -1,
                                        top: -2,
                                        child: Tooltip(
                                          message:
                                              'Delete Pin #${i + 1} (or drag down)',
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => widget.onDeleteStop(i),
                                            child: Container(
                                              width: 13,
                                              height: 13,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: _proDanger,
                                                shape: BoxShape.circle,
                                                border: Border.all(
                                                  color: Colors.white,
                                                  width: 1.0,
                                                ),
                                                boxShadow: const [
                                                  BoxShadow(
                                                    color: Colors.black87,
                                                    blurRadius: 2,
                                                  ),
                                                ],
                                              ),
                                              child: const Icon(
                                                Icons.close_rounded,
                                                size: 8.5,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
        ),
        if (deletingNow)
          Container(
            margin: const EdgeInsets.only(top: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: _proDanger.withAlpha(38),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _proDanger.withAlpha(160)),
            ),
            child: Text(
              'Release mouse to delete Pin #${activeDrag + 1}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w700,
                color: _proDanger,
              ),
            ),
          ),
      ],
    );
  }
}

/// Live-editable Seal / Stamp Properties Editor displayed in the Image Studio
/// Properties Panel whenever a Seal layer is selected on canvas.
class _PsSealPropertiesEditor extends StatefulWidget {
  final PsLayer layer;
  final void Function({bool recordUndo}) onApplyLive;

  const _PsSealPropertiesEditor({
    super.key,
    required this.layer,
    required this.onApplyLive,
  });

  @override
  State<_PsSealPropertiesEditor> createState() =>
      _PsSealPropertiesEditorState();
}

class _PsSealPropertiesEditorState extends State<_PsSealPropertiesEditor> {
  static const List<({String id, String label})> _styles = [
    (id: 'classic_ring', label: 'Classic Official Double Ring'),
    (id: 'wax_scallop', label: 'Scalloped Wax / Starburst Badge'),
    (id: 'vintage_distressed', label: 'Vintage Distressed Rubber Stamp'),
    (id: 'rect_office', label: 'Rectangular Approved Office Stamp'),
    (id: 'royal_ribbon', label: 'Royal Award Seal with Dual Ribbons'),
    (id: 'shield_crest', label: 'Heraldic Emblem Shield Crest'),
  ];

  late final TextEditingController _centerCtrl;
  late final TextEditingController _topCtrl;
  late final TextEditingController _bottomCtrl;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _centerCtrl = TextEditingController(text: widget.layer.sealCenterText);
    _topCtrl = TextEditingController(text: widget.layer.sealTopText);
    _bottomCtrl = TextEditingController(text: widget.layer.sealBottomText);
  }

  @override
  void didUpdateWidget(covariant _PsSealPropertiesEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_centerCtrl.text != widget.layer.sealCenterText) {
      _centerCtrl.text = widget.layer.sealCenterText;
    }
    if (_topCtrl.text != widget.layer.sealTopText) {
      _topCtrl.text = widget.layer.sealTopText;
    }
    if (_bottomCtrl.text != widget.layer.sealBottomText) {
      _bottomCtrl.text = widget.layer.sealBottomText;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _centerCtrl.dispose();
    _topCtrl.dispose();
    _bottomCtrl.dispose();
    super.dispose();
  }

  void _scheduleRerender({bool recordUndo = false, int delayMs = 70}) {
    _debounce?.cancel();
    if (delayMs <= 0) {
      widget.onApplyLive(recordUndo: recordUndo);
      return;
    }
    _debounce = Timer(Duration(milliseconds: delayMs), () {
      if (mounted) widget.onApplyLive(recordUndo: recordUndo);
    });
  }

  Widget _sealSlider({
    required String label,
    required double value,
    required double min,
    required double max,
    required String display,
    required void Function(double) onChanged,
  }) {
    return Row(
      children: [
        SizedBox(
          width: 78,
          child: Text(
            label,
            style: const TextStyle(fontSize: 10, color: _proTextMuted),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              value: value.clamp(min, max).toDouble(),
              min: min,
              max: max,
              activeColor: const Color(0xFFF472B6),
              inactiveColor: Colors.white12,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 42,
          child: Text(
            display,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 9.8,
              fontWeight: FontWeight.w700,
              color: Color(0xFFF9A8D4),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.layer;
    final activeStyle = _styles.any((s) => s.id == l.sealStyle)
        ? l.sealStyle!
        : 'classic_ring';
    final sealPx =
        math.max<double>(l.width, l.height).clamp(160.0, 1400.0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          value: activeStyle,
          isDense: true,
          isExpanded: true,
          dropdownColor: _proBgCard,
          style: const TextStyle(fontSize: 10.8, color: _proText),
          decoration: const InputDecoration(
            labelText: 'Seal / Stamp Style',
            isDense: true,
          ),
          items: [
            for (final st in _styles)
              DropdownMenuItem<String>(
                value: st.id,
                child: Text(
                  st.label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: _proText),
                ),
              ),
          ],
          onChanged: (v) {
            if (v == null) return;
            setState(() => l.sealStyle = v);
            _scheduleRerender(recordUndo: true, delayMs: 0);
          },
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _centerCtrl,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Center Text (1-Line Auto-Fit)',
            isDense: true,
          ),
          onChanged: (v) {
            l.sealCenterText = v;
            _scheduleRerender(recordUndo: false, delayMs: 80);
          },
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _topCtrl,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Top Curved / Header Text',
            isDense: true,
          ),
          onChanged: (v) {
            l.sealTopText = v;
            _scheduleRerender(recordUndo: false, delayMs: 80);
          },
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _bottomCtrl,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Bottom Curved / Footer Text',
            isDense: true,
          ),
          onChanged: (v) {
            l.sealBottomText = v;
            _scheduleRerender(recordUndo: false, delayMs: 80);
          },
        ),
        const SizedBox(height: 8),
        StudioColorSwatchButton(
          label: 'Seal / Ink Color',
          color: l.sealColor,
          onColorPicked: (c) {
            setState(() => l.sealColor = c);
            _scheduleRerender(recordUndo: true, delayMs: 0);
          },
        ),
        const SizedBox(height: 6),
        _sealSlider(
          label: 'Center Text',
          value: l.sealCenterTextScale,
          min: 0.4,
          max: 1.6,
          display: '${(l.sealCenterTextScale * 100).round()}%',
          onChanged: (v) {
            setState(() => l.sealCenterTextScale = v);
            _scheduleRerender(recordUndo: false, delayMs: 45);
          },
        ),
        _sealSlider(
          label: 'Arc Text',
          value: l.sealArcTextScale,
          min: 0.5,
          max: 1.5,
          display: '${(l.sealArcTextScale * 100).round()}%',
          onChanged: (v) {
            setState(() => l.sealArcTextScale = v);
            _scheduleRerender(recordUndo: false, delayMs: 45);
          },
        ),
        _sealSlider(
          label: 'Seal Size',
          value: sealPx,
          min: 160.0,
          max: 1400.0,
          display: '${sealPx.round()}px',
          onChanged: (v) {
            setState(() {
              l.width = v;
              l.height = v;
            });
            _scheduleRerender(recordUndo: false, delayMs: 65);
          },
        ),
      ],
    );
  }
}
