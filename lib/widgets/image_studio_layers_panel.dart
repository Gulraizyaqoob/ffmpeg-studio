// Image Studio Pro — lib/widgets/image_studio_layers_panel.dart
// Photoshop Layers Panel with Search, Type Filters, Color Tags, Smart Filter Badges, Drag-Reorder & fx Menu
part of 'image_editor_studio.dart';

extension _ImageEditorStudioLayersPanel on _ImageEditorStudioState {
  GlobalKey _keyForLayerRow(String id) =>
      _layerRowKeys.putIfAbsent(id, () => GlobalKey());

  /// Returns global vertical [top, bottom] bounds of a rendered layer row, or null if off-screen.
  ({double top, double bottom})? _getLayerRowGlobalYBounds(String layerId) {
    final ctx = _layerRowKeys[layerId]?.currentContext;
    if (ctx == null) return null;
    final box = ctx.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final topLeft = box.localToGlobal(Offset.zero);
    return (top: topLeft.dy, bottom: topLeft.dy + box.size.height);
  }

  /// Checks whether a global pointer position falls inside ANY rendered layer row.
  bool _isPointerOverAnyLayerRow(
    Offset globalPos,
    List<({PsLayer layer, bool isChild})> displayRows,
  ) {
    for (final entry in displayRows) {
      final ctx = _layerRowKeys[entry.layer.id]?.currentContext;
      if (ctx == null) continue;
      final box = ctx.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      final tl = box.localToGlobal(Offset.zero);
      final rect = tl & box.size;
      if (rect.contains(globalPos)) return true;
    }
    return false;
  }

  /// Applies Photoshop-style Eye-Button drag visibility across all rows swiped through!
  void _handleEyeSwipePointerMove(
    Offset globalPos,
    List<({PsLayer layer, bool isChild})> displayRows,
  ) {
    final targetVis = _eyeSwipeTargetVisible;
    if (targetVis == null || displayRows.isEmpty) return;

    int? hitIdx;
    for (int i = 0; i < displayRows.length; i++) {
      final b = _getLayerRowGlobalYBounds(displayRows[i].layer.id);
      if (b != null && globalPos.dy >= b.top && globalPos.dy <= b.bottom) {
        hitIdx = i;
        break;
      }
    }
    if (hitIdx == null) return;

    final int fromIdx = _eyeSwipeLastRowIdx ?? hitIdx;
    final int lo = math.min(fromIdx, hitIdx);
    final int hi = math.max(fromIdx, hitIdx);
    bool changed = false;

    for (int i = lo; i <= hi; i++) {
      final l = displayRows[i].layer;
      if (_eyeSwipedLayerIds.add(l.id) || l.visible != targetVis) {
        if (l.visible != targetVis) {
          l.visible = targetVis;
          changed = true;
        }
      }
    }
    _eyeSwipeLastRowIdx = hitIdx;

    if (changed) {
      _set(() {
        _statusText = targetVis
            ? 'Showing ${_eyeSwipedLayerIds.length} layer(s)...'
            : 'Hiding ${_eyeSwipedLayerIds.length} layer(s)...';
      });
      _scheduleCanvasTick();
    }
  }

  /// Updates live Rubber-Band multi-selection inside the Layers Panel!
  void _updateLayersPanelRubberBand(
    Offset localPos,
    double globalY,
    List<({PsLayer layer, bool isChild})> displayRows,
  ) {
    final startGlobalY = _layersRubberBandStartGlobalY;
    if (startGlobalY == null) return;
    final double minY = math.min(startGlobalY, globalY);
    final double maxY = math.max(startGlobalY, globalY);

    final hitIds = <String>{};
    PsLayer? lastHit;
    if ((localPos - _layersRubberBandStart!).distance >= 4.0) {
      for (final entry in displayRows) {
        final b = _getLayerRowGlobalYBounds(entry.layer.id);
        if (b != null && b.bottom >= minY && b.top <= maxY) {
          hitIds.add(entry.layer.id);
          lastHit = entry.layer;
        }
      }
    }

    _set(() {
      _layersRubberBandEnd = localPos;
      _layersPanelFocused = true;
      if (!HardwareKeyboard.instance.isShiftPressed) {
        _selectedLayerIds
          ..clear()
          ..addAll(hitIds);
      } else {
        _selectedLayerIds.addAll(hitIds);
      }
      _selectedLayerId = lastHit?.id ??
          (_selectedLayerIds.isNotEmpty ? _selectedLayerIds.last : null);
      _editingMask = false;
      _statusText = _selectedLayerIds.isEmpty
          ? 'Drag across layers to select them...'
          : 'Selected ${_selectedLayerIds.length} layer(s) in Layers Panel';
    });
    _scheduleCanvasTick();
  }

  bool _layerMatchesPanelFilter(PsLayer l) {
    final q = _layerSearchQuery.trim().toLowerCase();
    if (q.isNotEmpty) {
      final inName = l.name.toLowerCase().contains(q);
      final inText = l.type == 'text' && l.text.toLowerCase().contains(q);
      final inTag = (l.colorTag ?? '').toLowerCase().contains(q);
      if (!inName && !inText && !inTag) return false;
    }
    switch (_layerTypeFilter) {
      case 'image':
        return l.type == 'image' || l.type == 'smart_object';
      case 'text':
        return l.type == 'text';
      case 'shape':
        return l.type == 'shape' || l.type == 'gradient' || l.type == 'paint';
      case 'fx':
        return l.hasAnyFx || l.hasAnySmartFilter || l.hasMask;
      default:
        return true;
    }
  }

  List<({PsLayer layer, bool isChild})> _buildVisibleLayerDisplayRows() {
    final rows = <({PsLayer layer, bool isChild})>[];
    final bool filtering =
        _layerSearchQuery.trim().isNotEmpty || _layerTypeFilter != 'all';
    final groups = <String, PsLayer>{
      for (final l in _layers)
        if (l.type == 'group') l.id: l,
    };

    for (int i = _layers.length - 1; i >= 0; i--) {
      final l = _layers[i];
      if (l.type == 'group') {
        final children = <PsLayer>[];
        for (int cIdx = _layers.length - 1; cIdx >= 0; cIdx--) {
          final child = _layers[cIdx];
          if (child.type != 'group' && child.groupId == l.id) {
            if (!filtering || _layerMatchesPanelFilter(child)) {
              children.add(child);
            }
          }
        }
        if (!filtering || _layerMatchesPanelFilter(l) || children.isNotEmpty) {
          rows.add((layer: l, isChild: false));
          if (l.groupExpanded || filtering) {
            for (final child in children) {
              rows.add((layer: child, isChild: true));
            }
          }
        }
      } else if (l.groupId == null || !groups.containsKey(l.groupId)) {
        if (!filtering || _layerMatchesPanelFilter(l)) {
          rows.add((layer: l, isChild: false));
        }
      }
    }
    return rows;
  }

  Widget _buildPhotoshopLayersPanel(StudioThemePalette th) {
    if (_layerRowKeys.length > _layers.length + 32) {
      final activeIds = _layers.map((l) => l.id).toSet();
      _layerRowKeys.removeWhere((id, _) => !activeIds.contains(id));
    }
    final sel = _selectedLayer;
    final displayRows = _buildVisibleLayerDisplayRows();
    final selCount = _selectedLayerIds.isNotEmpty
        ? _selectedLayerIds.length
        : (sel != null ? 1 : 0);

    // Ultra-Compact Photoshop Row / Thumbnail sizing for S | M | L
    final double thumbSize = _layerRowSizeMode == 0
        ? 15.0
        : (_layerRowSizeMode == 1 ? 21.0 : 28.0);
    final double rowVPad = _layerRowSizeMode == 0
        ? 1.5
        : (_layerRowSizeMode == 1 ? 2.5 : 3.5);
    final double titleFontSz = _layerRowSizeMode == 0
        ? 9.4
        : (_layerRowSizeMode == 1 ? 9.9 : 10.4);
    final double rowIconSz = _layerRowSizeMode == 0 ? 11.5 : 12.5;

    return Container(
      key: _layersPanelDropKey,
      width: _layersPanelWidth,
      decoration: BoxDecoration(
        color: _proBgPanel,
        border: Border(
          left: BorderSide(
            color: (_isOsFileDragging && _isOsDragOverLayers)
                ? _proAccentLight
                : _proBorder,
            width: (_isOsFileDragging && _isOsDragOverLayers) ? 2.0 : 1.0,
          ),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Header: Clean Neutral Photoshop Layers Header + S|M|L + Select All
          Container(
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(bottom: BorderSide(color: _proBorder)),
            ),
            child: Row(
              children: [
                const Text(
                  'LAYERS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: _proText,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: selCount > 1
                        ? _proAccent.withAlpha(45)
                        : _proBgControl,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    selCount > 1
                        ? '$selCount sel'
                        : '${_layers.length}',
                    style: TextStyle(
                      fontSize: 9.2,
                      fontFamily: 'Consolas',
                      color: selCount > 1 ? _proAccentLight : _proTextMuted,
                    ),
                  ),
                ),
                if (_layersPanelFocused && _layers.length > 1) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message:
                        'Layers Focused: Press ↑ / ↓ to step through layers (Shift+↑/↓ multi-select • Click Canvas to move with arrows)',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: _proAccent.withAlpha(42),
                        borderRadius: BorderRadius.circular(3),
                        border: Border.all(
                            color: _proAccent.withAlpha(140), width: 0.8),
                      ),
                      child: const Text(
                        '↑↓',
                        style: TextStyle(
                          fontSize: 8.6,
                          fontWeight: FontWeight.w700,
                          color: _proAccentLight,
                        ),
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (_layers.length > 1)
                  Tooltip(
                    message: 'Select All Layers (Ctrl+A) • Shift+Click for Range',
                    child: InkWell(
                      onTap: _selectAllLayers,
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        height: 20,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: _proBgControl,
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: _proBorder),
                        ),
                        child: const Center(
                          widthFactor: 1.0,
                          child: Text(
                            'All',
                            style: TextStyle(fontSize: 9, color: _proTextMuted),
                          ),
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 5),
                // Layer Thumbnail Size (S | M | L)
                Container(
                  height: 20,
                  padding: const EdgeInsets.all(1.5),
                  decoration: BoxDecoration(
                    color: _proBgCard,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: _proBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final sz in const [(0, 'S'), (1, 'M'), (2, 'L')])
                        Tooltip(
                          message: sz.$1 == 0
                              ? 'Small Rows'
                              : (sz.$1 == 1 ? 'Medium Rows' : 'Large Thumbnails'),
                          child: InkWell(
                            onTap: () =>
                                _set(() => _layerRowSizeMode = sz.$1),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              width: 18,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _layerRowSizeMode == sz.$1
                                    ? _proAccent
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                sz.$2,
                                style: TextStyle(
                                  fontSize: 8.6,
                                  fontWeight: FontWeight.w700,
                                  color: _layerRowSizeMode == sz.$1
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
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Collapse Layers Panel',
                  child: InkWell(
                    onTap: () => _set(() => _showLayersPanel = false),
                    borderRadius: BorderRadius.circular(4),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.chevron_right_rounded,
                          size: 16, color: _proTextMuted),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Compact Layer Search & Type Filter Bar (All | Img | Txt | Shp | fx/SF)
          Container(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
            decoration: const BoxDecoration(
              color: _proBgPanel,
              border: Border(bottom: BorderSide(color: _proBorderSubtle)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 22,
                  child: TextField(
                    controller: _layerSearchCtrl,
                    focusNode: _layerSearchFocusNode,
                    style: const TextStyle(fontSize: 9.8, color: _proText),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: _proBgHeader,
                      hintText: 'Search layers or tag...',
                      hintStyle:
                          const TextStyle(fontSize: 9.2, color: _proTextDim),
                      prefixIcon: const Icon(Icons.search_rounded,
                          size: 13, color: _proTextDim),
                      prefixIconConstraints:
                          const BoxConstraints(minWidth: 22, minHeight: 20),
                      suffixIcon: _layerSearchQuery.isNotEmpty
                          ? InkWell(
                              onTap: () {
                                _layerSearchCtrl.clear();
                                _set(() => _layerSearchQuery = '');
                              },
                              child: const Icon(Icons.close_rounded,
                                  size: 12, color: _proTextMuted),
                            )
                          : null,
                      suffixIconConstraints:
                          const BoxConstraints(minWidth: 20, minHeight: 20),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4, vertical: 3),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                        borderSide: const BorderSide(color: _proBorderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                        borderSide: const BorderSide(color: _proBorderSubtle),
                      ),
                    ),
                    onChanged: (v) => _set(() => _layerSearchQuery = v),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    for (final flt in const [
                      ('all', 'All'),
                      ('image', 'Img'),
                      ('text', 'Txt'),
                      ('shape', 'Shp'),
                      ('fx', 'fx/SF'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 2),
                          child: InkWell(
                            onTap: () =>
                                _set(() => _layerTypeFilter = flt.$1),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              height: 17,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _layerTypeFilter == flt.$1
                                    ? _proAccent
                                    : _proBgHeader,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(
                                  color: _layerTypeFilter == flt.$1
                                      ? _proAccentLight
                                      : _proBorderSubtle,
                                ),
                              ),
                              child: Text(
                                flt.$2,
                                style: TextStyle(
                                  fontSize: 8.4,
                                  fontWeight: _layerTypeFilter == flt.$1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _layerTypeFilter == flt.$1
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
              ],
            ),
          ),

          // Photoshop-Exact Compact Blend Mode + Full-Width Opacity Slider + Click-Editable % Box!
          Container(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: const BoxDecoration(
              color: _proBgPanel,
              border: Border(bottom: BorderSide(color: _proBorderSubtle)),
            ),
            child: Opacity(
              opacity: sel == null ? 0.45 : 1.0,
              child: Row(
                children: [
                  // 1. Slim, Tight Blend Mode Pill (Zero wasted space between label & dropdown arrow!)
                  PopupMenuButton<String>(
                    enabled: sel != null,
                    tooltip: 'Layer Blend Mode',
                    color: _proBgCard,
                    padding: EdgeInsets.zero,
                    onSelected: (v) {
                      if (sel == null) return;
                      _pushUndo('Blend Mode');
                      _set(() {
                        sel.blendModeId = v;
                        if (sel.type == 'group') {
                          for (final child in _getStyleableChildrenOfGroup(sel)) {
                            child.blendModeId = v;
                          }
                        }
                      });
                      _scheduleCanvasTick();
                    },
                    itemBuilder: (_) => [
                      for (final e in PsLayer.blendModes.entries)
                        CheckedPopupMenuItem<String>(
                          value: e.key,
                          checked: (sel?.blendModeId ?? 'normal') == e.key,
                          height: 28,
                          child: Text(
                            e.value.label,
                            style: const TextStyle(
                                fontSize: 10.5, color: _proText),
                          ),
                        ),
                    ],
                    child: Container(
                      height: 21,
                      padding: const EdgeInsets.only(left: 5, right: 2),
                      decoration: BoxDecoration(
                        color: _proBgControl,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: _proBorder),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            switch (sel?.blendModeId ?? 'normal') {
                              'multiply' => 'Multiply',
                              'screen' => 'Screen',
                              'overlay' => 'Overlay',
                              'darken' => 'Darken',
                              'lighten' => 'Lighten',
                              'softLight' => 'Soft Lt',
                              'difference' => 'Diff',
                              'plus' => 'Add',
                              _ => 'Normal',
                            },
                            style: const TextStyle(
                              fontSize: 9.2,
                              fontWeight: FontWeight.w500,
                              color: _proText,
                            ),
                          ),
                          const SizedBox(width: 1),
                          const Icon(Icons.arrow_drop_down_rounded,
                              size: 14, color: _proTextMuted),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    'Opac',
                    style: TextStyle(fontSize: 9.0, color: _proTextMuted),
                  ),
                  const SizedBox(width: 5),
                  // 2. Zero-Padding Full-Track Photoshop Opacity Slider (Always 100% visible, never squished!)
                  Expanded(
                    child: LayoutBuilder(
                      builder: (_, sBox) {
                        final trackW = math.max(24.0, sBox.maxWidth);
                        final opac = (sel?.opacity ?? 1.0).clamp(0.0, 1.0);
                        void applyAtDx(double dx) {
                          if (sel == null) return;
                          final nextV = (dx / trackW).clamp(0.0, 1.0);
                          _set(() {
                            sel.opacity = nextV;
                            if (_editingLayerOpacity) {
                              _layerOpacityCtrl.text =
                                  '${(nextV * 100).round()}';
                            }
                          });
                          _scheduleCanvasTick();
                        }

                        return MouseRegion(
                          cursor: sel == null
                              ? SystemMouseCursors.basic
                              : SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: sel == null
                                ? null
                                : (d) {
                                    _pushUndo('Layer Opacity');
                                    applyAtDx(d.localPosition.dx);
                                  },
                            onHorizontalDragStart: sel == null
                                ? null
                                : (d) {
                                    _pushUndo('Layer Opacity');
                                    applyAtDx(d.localPosition.dx);
                                  },
                            onHorizontalDragUpdate: sel == null
                                ? null
                                : (d) => applyAtDx(d.localPosition.dx),
                            child: SizedBox(
                              height: 22,
                              width: trackW,
                              child: Stack(
                                alignment: Alignment.centerLeft,
                                clipBehavior: Clip.none,
                                children: [
                                  // Full Background Track
                                  Container(
                                    height: 3.0,
                                    width: trackW,
                                    decoration: BoxDecoration(
                                      color: _proBgHeader,
                                      borderRadius: BorderRadius.circular(2),
                                      border: Border.all(
                                          color: _proBorder, width: 0.5),
                                    ),
                                  ),
                                  // Active Blue Filled Track
                                  Container(
                                    height: 3.0,
                                    width: (trackW * opac).clamp(0.0, trackW),
                                    decoration: BoxDecoration(
                                      color: _proAccent,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  // Crisp White Draggable Thumb
                                  Positioned(
                                    left: ((trackW - 10.0) * opac)
                                        .clamp(0.0, math.max(0.0, trackW - 10.0)),
                                    child: Container(
                                      width: 10,
                                      height: 10,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: _proAccent, width: 1.4),
                                        boxShadow: const [
                                          BoxShadow(
                                            color: Colors.black54,
                                            blurRadius: 3,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  // 3. Click-Editable Opacity Percentage Box (Click -> Type 0..100 + Enter!)
                  Tooltip(
                    message: sel == null
                        ? 'Select a layer to adjust opacity'
                        : 'Click to type exact Opacity (0–100%)',
                    child: (_editingLayerOpacity && sel != null)
                        ? Builder(builder: (_) {
                            _layerOpacityFocusNode.onKeyEvent = (_, ev) =>
                                _handlePsNumericArrowKey(
                                  event: ev,
                                  controller: _layerOpacityCtrl,
                                  fallbackValue: sel.opacity * 100.0,
                                  min: 0.0,
                                  max: 100.0,
                                  onEscape: () =>
                                      _commitLayerOpacityInput(sel, cancel: true),
                                  onSubmit: () => _commitLayerOpacityInput(sel),
                                  onValueStepped: (pctVal) {
                                    _pushDebouncedTextUndo('Layer Opacity');
                                    _set(() {
                                      sel.opacity = (pctVal / 100.0).clamp(0.0, 1.0);
                                    });
                                    _scheduleCanvasTick();
                                  },
                                );
                            return SizedBox(
                            width: 38,
                            height: 21,
                            child: TextField(
                              controller: _layerOpacityCtrl,
                              focusNode: _layerOpacityFocusNode,
                              autofocus: true,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.]')),
                              ],
                              style: const TextStyle(
                                fontSize: 9.2,
                                fontFamily: 'Consolas',
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                              cursorColor: _proAccentLight,
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: _proBgHeader,
                                contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 3, vertical: 4),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(3),
                                  borderSide:
                                      const BorderSide(color: _proAccent),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(3),
                                  borderSide: const BorderSide(
                                      color: _proAccentLight, width: 1.2),
                                ),
                              ),
                              onSubmitted: (_) =>
                                  _commitLayerOpacityInput(sel),
                              onTapOutside: (_) =>
                                  _commitLayerOpacityInput(sel),
                            ),
                          );
                          })
                        : InkWell(
                            onTap: sel == null
                                ? null
                                : () => _startEditingLayerOpacity(sel),
                            borderRadius: BorderRadius.circular(3),
                            child: Container(
                              width: 38,
                              height: 21,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _proBgControl,
                                borderRadius: BorderRadius.circular(3),
                                border: Border.all(color: _proBorder),
                              ),
                              child: Text(
                                sel == null
                                    ? '--'
                                    : '${(sel.opacity * 100).round()}%',
                                style: const TextStyle(
                                  fontSize: 9.0,
                                  fontFamily: 'Consolas',
                                  fontWeight: FontWeight.w600,
                                  color: _proText,
                                ),
                              ),
                            ),
                          ),
                  ),
                  if (sel != null && sel.opacity < 0.995) ...[
                    const SizedBox(width: 2),
                    Tooltip(
                      message: 'Reset Layer Opacity to 100%',
                      child: InkWell(
                        onTap: () {
                          _pushUndo('Reset Layer Opacity');
                          _set(() => sel.opacity = 1.0);
                          _scheduleCanvasTick();
                        },
                        borderRadius: BorderRadius.circular(3),
                        child: const Padding(
                          padding: EdgeInsets.all(2),
                          child: Icon(Icons.replay_rounded,
                              size: 11.5, color: _proAccentLight),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // Full-Height Layer List (Drag-Select Box, Eye-Swipe Hide/Show, Shift+Click Range, Ctrl+Click!)
          Expanded(
            child: displayRows.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text(
                        'No layers yet\nClick + New Layer, Group, or Open Image',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 10.5, color: _proTextDim),
                      ),
                    ),
                  )
                : Listener(
                    key: _layersListKey,
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (ev) {
                      if ((ev.buttons & kPrimaryButton) == 0) return;
                      if (_eyeSwipeTargetVisible != null) return;
                      final isCtrl = HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isMetaPressed;
                      final overRow =
                          _isPointerOverAnyLayerRow(ev.position, displayRows);
                      // Start Rubber-Band Drag-Select when dragging from empty space below layers (or Ctrl+Drag)
                      if (!overRow || isCtrl) {
                        _set(() {
                          _layersRubberBandStart = ev.localPosition;
                          _layersRubberBandEnd = ev.localPosition;
                          _layersRubberBandStartGlobalY = ev.position.dy;
                          _layersPanelFocused = true;
                          if (!HardwareKeyboard.instance.isShiftPressed) {
                            _selectedLayerId = null;
                            _selectedLayerIds.clear();
                            _layerSelectionAnchorId = null;
                            _editingMask = false;
                          }
                        });
                        _studioFocusNode.requestFocus();
                        _scheduleCanvasTick();
                      }
                    },
                    onPointerMove: (ev) {
                      if (_eyeSwipeTargetVisible != null) {
                        _handleEyeSwipePointerMove(ev.position, displayRows);
                        return;
                      }
                      if (_layersRubberBandStart != null) {
                        _updateLayersPanelRubberBand(
                          ev.localPosition,
                          ev.position.dy,
                          displayRows,
                        );
                      }
                    },
                    onPointerUp: (_) {
                      if (_eyeSwipeTargetVisible != null) {
                        final count = _eyeSwipedLayerIds.length;
                        final vis = _eyeSwipeTargetVisible!;
                        _set(() {
                          _eyeSwipeTargetVisible = null;
                          _eyeSwipedLayerIds.clear();
                          _eyeSwipeLastRowIdx = null;
                          if (count > 1) {
                            _statusText = vis
                                ? 'Shown $count layers'
                                : 'Hidden $count layers';
                          }
                        });
                      }
                      if (_layersRubberBandStart != null) {
                        final count = _selectedLayerIds.length;
                        _set(() {
                          _layersRubberBandStart = null;
                          _layersRubberBandEnd = null;
                          _layersRubberBandStartGlobalY = null;
                          if (count == 1) {
                            final only = _selectedLayer;
                            if (only != null && only.type == 'text') {
                              _textEditCtrl.text = only.text;
                            }
                            _statusText = 'Selected "${only?.name ?? "Layer"}"';
                          } else if (count > 1) {
                            _statusText =
                                'Selected $count layers (Drag, Move with Arrows, Group, or Delete)';
                          }
                        });
                      }
                    },
                    onPointerCancel: (_) {
                      if (_eyeSwipeTargetVisible != null ||
                          _layersRubberBandStart != null) {
                        _set(() {
                          _eyeSwipeTargetVisible = null;
                          _eyeSwipedLayerIds.clear();
                          _eyeSwipeLastRowIdx = null;
                          _layersRubberBandStart = null;
                          _layersRubberBandEnd = null;
                          _layersRubberBandStartGlobalY = null;
                        });
                      }
                    },
                    child: Stack(
                      children: [
                        ListView.builder(
                          controller: _layersScrollCtrl,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 3),
                          itemCount: displayRows.length,
                    itemBuilder: (_, rIdx) {
                      final entry = displayRows[rIdx];
                      final l = entry.layer;
                      final isChild = entry.isChild;
                      final isGroup = l.type == 'group';
                      final isSel = _isLayerSelected(l.id);
                      final isPrimarySel = l.id == _selectedLayerId;
                      final childCount = isGroup
                          ? _layers
                              .where((c) => c.type != 'group' && c.groupId == l.id)
                              .length
                          : 0;
                      final icon = switch (l.type) {
                        'group' => l.groupExpanded
                            ? Icons.folder_open_rounded
                            : Icons.folder_rounded,
                        'image' => Icons.image_outlined,
                        'paint' => Icons.brush_outlined,
                        'shape' => Icons.category_outlined,
                        'text' => Icons.title_rounded,
                        'gradient' => Icons.gradient_rounded,
                        'smart_object' => Icons.inventory_2_outlined,
                        'adjustment' => Icons.contrast_rounded,
                        _ => Icons.layers_outlined,
                      };

                      Widget buildLayerThumb() {
                        if ((l.type == 'image' || l.type == 'smart_object') &&
                            l.decodedImage != null) {
                          Widget imgW = RawImage(
                            image: l.decodedImage,
                            width: thumbSize,
                            height: thumbSize,
                            fit: BoxFit.cover,
                          );
                          if (l.fxColorOverlayEnabled && l.fxColorOverlayOpacity > 0.01) {
                            imgW = ColorFiltered(
                              colorFilter: ColorFilter.mode(
                                l.fxColorOverlayColor
                                    .withOpacity(l.fxColorOverlayOpacity.clamp(0.0, 1.0)),
                                BlendMode.srcATop,
                              ),
                              child: imgW,
                            );
                          }
                          return ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: imgW,
                          );
                        }
                        if (l.type == 'gradient') {
                          return Container(
                            width: thumbSize,
                            height: thumbSize,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(3),
                              gradient: LinearGradient(
                                colors: [l.gradColor1, l.gradColor2],
                              ),
                            ),
                          );
                        }
                        if (l.type == 'text') {
                          return Center(
                            child: Text(
                              'T',
                              style: TextStyle(
                                fontSize: thumbSize * 0.52,
                                fontWeight: FontWeight.w800,
                                color: _proText,
                              ),
                            ),
                          );
                        }
                        if (l.type == 'shape') {
                          return Icon(icon,
                              size: thumbSize * 0.54, color: l.fillColor);
                        }
                        return Icon(
                          icon,
                          size: thumbSize * 0.54,
                          color: _proTextMuted,
                        );
                      }

                      final isBeingDragged = _draggingLayerId != null &&
                          (_draggingLayerId == l.id ||
                              (_selectedLayerIds.contains(_draggingLayerId) &&
                                  _selectedLayerIds.contains(l.id)));
                      final isDropTarget = _dragHoverLayerId == l.id;
                      final showDropAbove =
                          isDropTarget && _dragHoverPlacement == 'above';
                      final showDropBelow =
                          isDropTarget && _dragHoverPlacement == 'below';
                      final showDropInto =
                          isDropTarget && _dragHoverPlacement == 'into';

                      Widget dropLine() => Container(
                            height: 2.5,
                            margin: EdgeInsets.only(
                              left: isChild ? 16.0 : 2.0,
                              right: 2.0,
                              top: 1,
                              bottom: 1,
                            ),
                            decoration: BoxDecoration(
                              color: _proAccentLight,
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: [
                                BoxShadow(
                                  color: _proAccent.withAlpha(160),
                                  blurRadius: 4,
                                ),
                              ],
                            ),
                          );

                      final dragCount = (_selectedLayerIds.contains(l.id) &&
                              _selectedLayerIds.length > 1)
                          ? _selectedLayerIds.length
                          : 1;

                      final isBaseClipped = _isBaseOfClippingMask(l);
                      final double rowLeftIndent =
                          (isChild ? 14.0 : 0.0) +
                              (l.clippedToBelow && !isGroup ? 12.0 : 0.0);

                      final rowCard = GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => _handleLayerRowClick(l),
                        onDoubleTap: () {
                          if (_renamingLayerId == l.id) return;
                          if (isGroup) {
                            if (!_isLayerSelected(l.id)) {
                              _set(() => _setSingleLayerSelection(l.id));
                            }
                            _showLayerStylesFxDialog(l);
                          } else if (l.type == 'adjustment') {
                            _set(() {
                              _setSingleLayerSelection(l.id);
                              _rightPanelTab = 0;
                              _showPropsPanel = true;
                            });
                          } else {
                            if (!_isLayerSelected(l.id)) {
                              _set(() => _setSingleLayerSelection(l.id));
                            }
                            _showLayerStylesFxDialog(l);
                          }
                        },
                        onSecondaryTapUp: (d) =>
                            _showLayerContextMenu(l, d.globalPosition),
                        child: Container(
                          key: _keyForLayerRow(l.id),
                          margin: EdgeInsets.only(
                            bottom: _layerRowSizeMode == 0 ? 0.5 : 1.0,
                            left: rowLeftIndent,
                          ),
                          padding: EdgeInsets.symmetric(
                              horizontal: 4, vertical: rowVPad),
                          decoration: BoxDecoration(
                            color: showDropInto
                                ? _proAccent.withAlpha(72)
                                : (isSel
                                    ? _proAccent.withAlpha(42)
                                    : (isGroup ? _proBgControl : _proBgCard)),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: showDropInto
                                  ? _proAccentLight
                                  : (isSel
                                      ? (isPrimarySel
                                          ? _proAccent
                                          : _proAccent.withAlpha(155))
                                      : _proBorderSubtle),
                              width: showDropInto
                                  ? 1.5
                                  : (isPrimarySel ? 1.1 : 0.8),
                            ),
                          ),
                          child: Row(
                            children: [
                              // Subtle Drag Handle Grip Indicator
                              Padding(
                                padding: const EdgeInsets.only(right: 1),
                                child: Icon(
                                  Icons.drag_indicator_rounded,
                                  size: _layerRowSizeMode == 0 ? 10.5 : 11.5,
                                  color: _proTextDim,
                                ),
                              ),
                              // Visibility Eye (Click = Toggle • Click & Drag Up/Down = Hide/Show Multiple Layers!)
                              Listener(
                                behavior: HitTestBehavior.opaque,
                                onPointerDown: (ev) {
                                  if ((ev.buttons & kPrimaryButton) == 0) return;
                                  final nextVis = !l.visible;
                                  _pushUndo(nextVis ? 'Show Layers' : 'Hide Layers');
                                  _set(() {
                                    _eyeSwipeTargetVisible = nextVis;
                                    _eyeSwipedLayerIds
                                      ..clear()
                                      ..add(l.id);
                                    _eyeSwipeLastRowIdx = rIdx;
                                    l.visible = nextVis;
                                  });
                                  _scheduleCanvasTick();
                                },
                                child: MouseRegion(
                                  cursor: SystemMouseCursors.click,
                                  child: Padding(
                                    padding: EdgeInsets.all(
                                        _layerRowSizeMode == 0 ? 1 : 1.5),
                                    child: Icon(
                                      l.visible
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: rowIconSz,
                                      color: l.visible
                                          ? _proTextMuted
                                          : _proTextDim.withAlpha(120),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 3),

                              // Group Expand/Collapse Chevron
                              if (isGroup) ...[
                                InkWell(
                                  onTap: () => _set(
                                      () => l.groupExpanded = !l.groupExpanded),
                                  child: Icon(
                                    l.groupExpanded
                                        ? Icons.keyboard_arrow_down_rounded
                                        : Icons.keyboard_arrow_right_rounded,
                                    size: 15,
                                    color: _proTextMuted,
                                  ),
                                ),
                                const SizedBox(width: 2),
                              ],

                              if (l.clippedToBelow && !isGroup)
                                Tooltip(
                                  message:
                                      'Clipped to layer below — Click or Alt+Click to release',
                                  child: InkWell(
                                    onTap: () => _toggleClippingMask(l),
                                    borderRadius: BorderRadius.circular(3),
                                    child: const Padding(
                                      padding: EdgeInsets.only(
                                          right: 4, top: 2, bottom: 2),
                                      child: Icon(
                                        Icons.subdirectory_arrow_right_rounded,
                                        size: 14,
                                        color: _proAccentLight,
                                      ),
                                    ),
                                  ),
                                ),

                              // Layer Content Thumbnail
                              GestureDetector(
                                onTap: () => _handleLayerRowClick(l),
                                child: Container(
                                  width: thumbSize,
                                  height: thumbSize,
                                  decoration: BoxDecoration(
                                    color: _proBgHeader,
                                    borderRadius: BorderRadius.circular(3),
                                    border: Border.all(
                                      color: (isPrimarySel && !_editingMask)
                                          ? Colors.white70
                                          : _proBorder,
                                      width: (isPrimarySel && !_editingMask)
                                          ? 1.2
                                          : 0.8,
                                    ),
                                  ),
                                  child: buildLayerThumb(),
                                ),
                              ),

                              // Photoshop Mask Link/Unlink Chain + Mask Thumbnail (Click Mask -> Press Delete to delete MASK ONLY!)
                              if (l.hasMask && !isGroup) ...[
                                const SizedBox(width: 2),
                                Tooltip(
                                  message: l.maskLinked
                                      ? 'Mask Linked to Layer (Click to Unlink)'
                                      : 'Mask Unlinked (Click to Re-Link)',
                                  child: InkWell(
                                    onTap: () {
                                      _pushUndo('Toggle Mask Link');
                                      _set(() {
                                        l.maskLinked = !l.maskLinked;
                                        _statusText = l.maskLinked
                                            ? 'Linked Mask to "${l.name}"'
                                            : 'Unlinked Mask from "${l.name}" — move layer/mask independently!';
                                      });
                                    },
                                    borderRadius: BorderRadius.circular(3),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 1.5, vertical: 2),
                                      child: Icon(
                                        l.maskLinked
                                            ? Icons.link_rounded
                                            : Icons.link_off_rounded,
                                        size: _layerRowSizeMode == 0
                                            ? 10.5
                                            : 12.0,
                                        color: l.maskLinked
                                            ? _proAccentLight
                                            : _proTextDim,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Draggable<String>(
                                  data: 'mask:${l.id}',
                                  dragAnchorStrategy: pointerDragAnchorStrategy,
                                  feedback: Transform.translate(
                                    offset: const Offset(10, -14),
                                    child: Material(
                                      color: Colors.transparent,
                                      elevation: 8,
                                      child: Container(
                                        height: 26,
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8),
                                        decoration: BoxDecoration(
                                          color: _proBgHeader.withAlpha(245),
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                              color: _proDanger, width: 1.2),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.masks_outlined,
                                                size: 13, color: Colors.white),
                                            const SizedBox(width: 5),
                                            Text(
                                              'Mask (${l.name}) → Drop on Trash',
                                              style: const TextStyle(
                                                fontSize: 9.8,
                                                fontWeight: FontWeight.w600,
                                                color: _proText,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  child: Tooltip(
                                  message: l.maskDisabled
                                      ? 'Mask Temporarily Disabled (Shift+Click to Re-Enable) • Drag to Trash to Delete Mask'
                                      : 'Click to Paint Mask • Shift+Click to Disable (Red X) • Drag to Trash to Delete Mask ONLY',
                                  child: GestureDetector(
                                    onTap: () => _handleLayerRowClick(l,
                                        fromMaskThumb: true),
                                    onSecondaryTapUp: (d) =>
                                        _showLayerContextMenu(
                                            l, d.globalPosition),
                                    child: Container(
                                      width:
                                          (thumbSize * 0.95).clamp(14.0, 26.0),
                                      height:
                                          (thumbSize * 0.95).clamp(14.0, 26.0),
                                      clipBehavior: Clip.antiAlias,
                                      decoration: BoxDecoration(
                                        color: Colors.black,
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                          color: l.maskDisabled
                                              ? _proDanger
                                              : ((isPrimarySel && _editingMask)
                                                  ? _proAccentLight
                                                  : Colors.white54),
                                          width: (l.maskDisabled ||
                                                  (isPrimarySel && _editingMask))
                                              ? 1.8
                                              : 0.9,
                                        ),
                                      ),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          if (l.cachedMaskImage != null)
                                            RawImage(
                                              image: l.cachedMaskImage,
                                              fit: BoxFit.fill,
                                              filterQuality: FilterQuality.low,
                                            )
                                          else
                                            CustomPaint(
                                              painter: _PsMaskThumbPainter(
                                                layer: l,
                                                docWidth: _docWidth,
                                                docHeight: _docHeight,
                                              ),
                                            ),
                                          if (l.maskDisabled)
                                            CustomPaint(
                                              painter: _PsRedCrossPainter(),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                ),
                              ],

                              const SizedBox(width: 5),
                              Expanded(
                                child: _renamingLayerId == l.id
                                    ? SizedBox(
                                        height: _layerRowSizeMode == 0 ? 18 : 20,
                                        child: TextField(
                                          controller: _layerRenameCtrl,
                                          focusNode: _layerRenameFocusNode,
                                          autofocus: true,
                                          style: TextStyle(
                                            fontSize: titleFontSz,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white,
                                          ),
                                          cursorColor: _proAccentLight,
                                          decoration: InputDecoration(
                                            isDense: true,
                                            filled: true,
                                            fillColor: _proBgHeader,
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                    horizontal: 5, vertical: 2),
                                            border: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              borderSide: const BorderSide(
                                                  color: _proAccent),
                                            ),
                                            focusedBorder: OutlineInputBorder(
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                              borderSide: const BorderSide(
                                                  color: _proAccentLight,
                                                  width: 1.2),
                                            ),
                                          ),
                                          onSubmitted: (_) =>
                                              _commitLayerRename(),
                                          onTapOutside: (_) =>
                                              _commitLayerRename(),
                                        ),
                                      )
                                    : Tooltip(
                                        message: isGroup
                                            ? 'Double-Click for Group Layer Style (fx) • Click Arrow to Expand/Collapse'
                                            : 'Double-Click for Layer Style (fx) • Click Pencil to Rename',
                                        waitDuration: const Duration(milliseconds: 650),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                if (PsLayer.colorForTag(l.colorTag) != null)
                                                  Container(
                                                    width: 5,
                                                    height: 10,
                                                    margin: const EdgeInsets.only(right: 4),
                                                    decoration: BoxDecoration(
                                                      color: PsLayer.colorForTag(l.colorTag),
                                                      borderRadius: BorderRadius.circular(2),
                                                    ),
                                                  ),
                                                Expanded(
                                                  child: Text(
                                                    l.name,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: titleFontSz,
                                                height: 1.12,
                                                fontWeight: isSel
                                                    ? FontWeight.w600
                                                    : FontWeight.w500,
                                                decoration: isBaseClipped
                                                    ? TextDecoration.underline
                                                    : TextDecoration.none,
                                                decorationColor:
                                                    _proAccentLight,
                                                color: _proText,
                                              ),
                                                  ),
                                                ),
                                                if (l.hasAnySmartFilter)
                                                  Container(
                                                    margin: const EdgeInsets.only(left: 3),
                                                    padding: const EdgeInsets.symmetric(
                                                        horizontal: 3, vertical: 0.5),
                                                    decoration: BoxDecoration(
                                                      color: const Color(0xFF06B6D4).withAlpha(48),
                                                      borderRadius: BorderRadius.circular(3),
                                                      border: Border.all(
                                                        color: const Color(0xFF22D3EE).withAlpha(150),
                                                        width: 0.7,
                                                      ),
                                                    ),
                                                    child: const Text(
                                                      'SF',
                                                      style: TextStyle(
                                                        fontSize: 7.4,
                                                        fontWeight: FontWeight.w800,
                                                        color: Color(0xFF22D3EE),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (_layerRowSizeMode > 0)
                                              Text(
                                                isGroup
                                                    ? 'Group ($childCount) • ${(l.opacity * 100).round()}%'
                                                    : '${l.type.isEmpty ? "Layer" : "${l.type[0].toUpperCase()}${l.type.substring(1)}"}${l.clippedToBelow ? " • Clipped" : ""}${l.hasMask ? " • Mask" : ""} • ${(l.opacity * 100).round()}%',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize:
                                                      _layerRowSizeMode == 1
                                                          ? 7.9
                                                          : 8.3,
                                                  height: 1.08,
                                                  color: _proTextDim,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                              ),

                              // Quick Rename Pencil on Primary Selected Layer (or Confirm Tick while renaming)
                              if (_renamingLayerId == l.id)
                                Tooltip(
                                  message: 'Save Layer Name (Enter)',
                                  child: InkWell(
                                    onTap: () => _commitLayerRename(),
                                    child: const Padding(
                                      padding: EdgeInsets.only(left: 3, right: 3),
                                      child: Icon(Icons.check_rounded,
                                          size: 13, color: Color(0xFF4ADE80)),
                                    ),
                                  ),
                                )
                              else if (isPrimarySel)
                                Tooltip(
                                  message: 'Rename Layer (or Double-Click Name)',
                                  child: InkWell(
                                    onTap: () => _startRenamingLayer(l),
                                    child: Padding(
                                      padding: const EdgeInsets.only(
                                          left: 2, right: 3),
                                      child: Icon(
                                        Icons.edit_outlined,
                                        size: _layerRowSizeMode == 0
                                            ? 11.0
                                            : 12.0,
                                        color: _proTextMuted,
                                      ),
                                    ),
                                  ),
                                ),

                              // Live fx Badge (Click to open Layer Styles)
                              if (l.hasAnyFx)
                                Tooltip(
                                  message: 'Edit Layer Styles (fx)',
                                  child: InkWell(
                                    onTap: () => _showLayerStylesFxDialog(l),
                                    borderRadius: BorderRadius.circular(3),
                                    child: Container(
                                      margin: const EdgeInsets.only(right: 4),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 4, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: _proAccent.withAlpha(45),
                                        borderRadius: BorderRadius.circular(3),
                                        border: Border.all(
                                            color: _proAccent.withAlpha(130)),
                                      ),
                                      child: const Text(
                                        'fx',
                                        style: TextStyle(
                                          fontSize: 8.8,
                                          fontStyle: FontStyle.italic,
                                          fontWeight: FontWeight.w800,
                                          color: _proAccentLight,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),

                              // Group / Ungroup Quick Toggle
                              if (!isGroup)
                                Tooltip(
                                  message: l.groupId != null
                                      ? 'Remove from Group'
                                      : 'Add to Group Folder',
                                  child: InkWell(
                                    onTap: () => _toggleLayerGroupMembership(l),
                                    child: Padding(
                                      padding: const EdgeInsets.only(right: 4),
                                      child: Icon(
                                        l.groupId != null
                                            ? Icons.drive_file_move_rtl_outlined
                                            : Icons.create_new_folder_outlined,
                                        size: 13,
                                        color: l.groupId != null
                                            ? _proAccentLight
                                            : _proTextDim,
                                      ),
                                    ),
                                  ),
                                ),

                              // Lock Toggle
                              InkWell(
                                onTap: () {
                                  _pushUndo(l.locked ? 'Unlock Layer' : 'Lock Layer');
                                  _set(() => l.locked = !l.locked);
                                },
                                child: Icon(
                                  l.locked
                                      ? Icons.lock_rounded
                                      : Icons.lock_open_rounded,
                                  size: 12.5,
                                  color: l.locked ? _proText : _proTextDim,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );

                      return Builder(
                        builder: (rowCtx) => DragTarget<String>(
                          onWillAcceptWithDetails: (details) =>
                              !details.data.startsWith('mask:') &&
                              details.data != l.id,
                          onMove: (details) {
                            final box =
                                rowCtx.findRenderObject() as RenderBox?;
                            if (box == null) return;
                            final localY =
                                box.globalToLocal(details.offset).dy;
                            final h = math.max(1.0, box.size.height);
                            final draggedIsGroup = _layers.any((x) =>
                                x.id == details.data && x.type == 'group');
                            String nextPlace;
                            if (isGroup && !draggedIsGroup) {
                              if (localY < h * 0.28) {
                                nextPlace = 'above';
                              } else if (localY > h * 0.72) {
                                nextPlace = 'below';
                              } else {
                                nextPlace = 'into';
                              }
                            } else {
                              nextPlace =
                                  (localY < h * 0.5) ? 'above' : 'below';
                            }
                            if (_dragHoverLayerId != l.id ||
                                _dragHoverPlacement != nextPlace) {
                              _set(() {
                                _dragHoverLayerId = l.id;
                                _dragHoverPlacement = nextPlace;
                              });
                            }
                          },
                          onLeave: (_) {
                            if (_dragHoverLayerId == l.id) {
                              _set(() {
                                _dragHoverLayerId = null;
                                _dragHoverPlacement = null;
                              });
                            }
                          },
                          onAcceptWithDetails: (details) {
                            final place = (_dragHoverLayerId == l.id &&
                                    _dragHoverPlacement != null)
                                ? _dragHoverPlacement!
                                : 'above';
                            _reorderDraggedLayers(
                              draggedId: details.data,
                              targetLayerId: l.id,
                              placement: place,
                            );
                          },
                          builder: (_, __, ___) => Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (showDropAbove) dropLine(),
                              Draggable<String>(
                                data: l.id,
                                maxSimultaneousDrags: (_renamingLayerId == l.id ||
                                        _eyeSwipeTargetVisible != null ||
                                        _layersRubberBandStart != null)
                                    ? 0
                                    : 1,
                                dragAnchorStrategy: pointerDragAnchorStrategy,
                                onDragStarted: () => _set(() {
                                  _draggingLayerId = l.id;
                                }),
                                onDragEnd: (_) {
                                  if (_draggingLayerId != null ||
                                      _dragHoverLayerId != null) {
                                    _set(() {
                                      _draggingLayerId = null;
                                      _dragHoverLayerId = null;
                                      _dragHoverPlacement = null;
                                    });
                                  }
                                },
                                onDraggableCanceled: (_, __) {
                                  if (_draggingLayerId != null ||
                                      _dragHoverLayerId != null) {
                                    _set(() {
                                      _draggingLayerId = null;
                                      _dragHoverLayerId = null;
                                      _dragHoverPlacement = null;
                                    });
                                  }
                                },
                                feedback: Transform.translate(
                                  offset: const Offset(10, -14),
                                  child: Material(
                                    color: Colors.transparent,
                                    elevation: 8,
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      height: 30,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: _proBgHeader.withAlpha(245),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: _proAccentLight, width: 1.2),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(icon,
                                              size: 14,
                                              color: _proAccentLight),
                                          const SizedBox(width: 6),
                                          Text(
                                            dragCount > 1
                                                ? 'Moving $dragCount Layers'
                                                : l.name,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w600,
                                              color: _proText,
                                              decoration: TextDecoration.none,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                childWhenDragging: Opacity(
                                  opacity: 0.35,
                                  child: rowCard,
                                ),
                                child: isBeingDragged
                                    ? Opacity(opacity: 0.35, child: rowCard)
                                    : rowCard,
                              ),
                              if (showDropBelow) dropLine(),
                              // PHOTOSHOP ALT+CLICK SEAM BETWEEN TWO LAYERS (Hover + Click while holding Alt to Clip / Unclip!)
                              if (!isGroup &&
                                  rIdx < displayRows.length - 1 &&
                                  _canClipLayerToBelow(l))
                                MouseRegion(
                                  cursor: _altHeld
                                      ? SystemMouseCursors.click
                                      : SystemMouseCursors.basic,
                                  onEnter: (_) {
                                    if (_altHeld ||
                                        HardwareKeyboard
                                            .instance.isAltPressed) {
                                      _set(() {
                                        _altHeld = true;
                                        _altHoverClipLayerId = l.id;
                                      });
                                    }
                                  },
                                  onHover: (_) {
                                    final altNow = HardwareKeyboard
                                        .instance.isAltPressed;
                                    if (altNow &&
                                        _altHoverClipLayerId != l.id) {
                                      _set(() {
                                        _altHeld = true;
                                        _altHoverClipLayerId = l.id;
                                      });
                                    } else if (!altNow &&
                                        _altHoverClipLayerId == l.id) {
                                      _set(() {
                                        _altHeld = false;
                                        _altHoverClipLayerId = null;
                                      });
                                    }
                                  },
                                  onExit: (_) {
                                    if (_altHoverClipLayerId == l.id) {
                                      _set(
                                          () => _altHoverClipLayerId = null);
                                    }
                                  },
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      if (_altHeld ||
                                          HardwareKeyboard
                                              .instance.isAltPressed) {
                                        _toggleClippingMask(l);
                                      }
                                    },
                                    child: AnimatedContainer(
                                      duration:
                                          const Duration(milliseconds: 90),
                                      height: _altHoverClipLayerId == l.id
                                          ? 18
                                          : (_altHeld ? 8 : 1.5),
                                      alignment: Alignment.center,
                                      child: _altHoverClipLayerId == l.id
                                          ? Row(
                                              children: [
                                                Expanded(
                                                  child: Container(
                                                    height: 1.5,
                                                    color: _proAccentLight,
                                                  ),
                                                ),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: _proAccent,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            4),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      const Icon(
                                                        Icons
                                                            .subdirectory_arrow_right_rounded,
                                                        size: 11,
                                                        color: Colors.white,
                                                      ),
                                                      const SizedBox(width: 3),
                                                      Text(
                                                        l.clippedToBelow
                                                            ? 'Release Clip'
                                                            : 'Clip to Below',
                                                        style: const TextStyle(
                                                          fontSize: 8.8,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                Expanded(
                                                  child: Container(
                                                    height: 1.5,
                                                    color: _proAccentLight,
                                                  ),
                                                ),
                                              ],
                                            )
                                          : (_altHeld
                                              ? Container(
                                                  height: 1.0,
                                                  margin: const EdgeInsets
                                                      .symmetric(horizontal: 6),
                                                  color: _proAccent
                                                      .withAlpha(110),
                                                )
                                              : const SizedBox.shrink()),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                        ),
                        if (_layersRubberBandStart != null &&
                            _layersRubberBandEnd != null)
                          Builder(
                            builder: (_) {
                              final r = Rect.fromPoints(
                                _layersRubberBandStart!,
                                _layersRubberBandEnd!,
                              );
                              return Positioned(
                                left: r.left,
                                top: r.top,
                                width: math.max(1.0, r.width),
                                height: math.max(1.0, r.height),
                                child: IgnorePointer(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: _proAccent.withAlpha(42),
                                      border: Border.all(
                                        color: _proAccentLight,
                                        width: 1.2,
                                      ),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
          ),

          // Responsive Auto-Wrapping Photoshop Layers Footer Bar
          // Single line when panel is wide; wraps neatly onto 2 rows when dragged narrower so NO tool ever hides!
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: const BoxDecoration(
              color: _proBgHeader,
              border: Border(top: BorderSide(color: _proBorder)),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _layerIconBtn(
                  Icons.add_box_outlined,
                  'New Empty Layer (+)',
                  () => _addNewEmptyLayer(),
                ),
                _layerIconBtn(
                  Icons.create_new_folder_outlined,
                  'New Group Folder (Ctrl+G • Wraps Selected)',
                  () => _addLayerGroup(wrapSelected: selCount > 0),
                ),
                _layerIconBtn(
                  Icons.add_photo_alternate_outlined,
                  'Import Image Layer',
                  _pickAndImportImage,
                ),
                _layerIconBtn(
                  Icons.title_rounded,
                  'Add Text Layer',
                  () => _addTextLayerAt(
                      Offset(_docWidth / 2.0, _docHeight / 2.0)),
                ),
                // Authentic Photoshop Bottom `fx` Layer Style Button & Quick Menu!
                PopupMenuButton<String>(
                  enabled: sel != null && sel.type != 'adjustment',
                  tooltip: sel == null || sel.type == 'adjustment'
                      ? 'Select a layer or group to add Layer Style (fx)'
                      : 'Add a Layer Style (fx) — Blending Options, Stroke, Glow, Color/Gradient/Pattern Overlay, Drop Shadow (Works on Groups too!)',
                  color: _proBgPanel,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(7),
                    side: const BorderSide(color: _proBorder),
                  ),
                  onSelected: (sec) {
                    if (sel == null) return;
                    if (sec == 'copy_fx') {
                      _set(() {
                        _copiedLayerStyle = sel.copy();
                        _statusText = 'Copied Layer Style from "${sel.name}"';
                      });
                    } else if (sec == 'paste_fx' && _copiedLayerStyle != null) {
                      _pushUndo('Paste Layer Style');
                      _set(() {
                        sel.copyFxFrom(_copiedLayerStyle!);
                        if (sel.type == 'group') {
                          _propagateGroupFxToChildren(sel);
                          _statusText =
                              'Pasted Layer Style onto Group "${sel.name}" and all its layers!';
                        } else {
                          _statusText = 'Pasted Layer Style onto "${sel.name}"!';
                        }
                      });
                      _scheduleCanvasTick();
                    } else if (sec == 'clear_fx') {
                      _pushUndo('Clear Layer Style');
                      _set(() {
                        sel.clearAllFx();
                        if (sel.type == 'group') {
                          for (final child in _getStyleableChildrenOfGroup(sel)) {
                            child.clearAllFx();
                          }
                          _statusText =
                              'Cleared all Layer Styles on Group "${sel.name}" and its layers';
                        } else {
                          _statusText = 'Cleared all Layer Styles on "${sel.name}"';
                        }
                      });
                      _scheduleCanvasTick();
                    } else {
                      _showLayerStylesFxDialog(
                        sel,
                        sec,
                        sec != 'blending',
                      );
                    }
                  },
                  itemBuilder: (_) {
                    final s = sel;
                    PopupMenuItem<String> fxItem(
                        String id, String label, bool active) {
                      return PopupMenuItem<String>(
                        value: id,
                        height: 29,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 14,
                              child: active
                                  ? const Icon(Icons.check_rounded,
                                      size: 13, color: _proAccentLight)
                                  : null,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: active ? Colors.white : _proText,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return [
                      fxItem('blending', 'Blending Options...', false),
                      const PopupMenuDivider(height: 6),
                      fxItem('bevel', 'Bevel & Emboss...', s?.fxBevelEnabled == true),
                      fxItem('stroke', 'Stroke...', s?.fxStrokeEnabled == true),
                      fxItem('inner_shadow', 'Inner Shadow...', s?.fxInnerShadowEnabled == true),
                      fxItem('inner_glow', 'Inner Glow...', s?.fxInnerGlowEnabled == true),
                      fxItem('satin', 'Satin...', s?.fxSatinEnabled == true),
                      fxItem('color_overlay', 'Color Overlay...', s?.fxColorOverlayEnabled == true),
                      fxItem('grad_overlay', 'Gradient Overlay...', s?.fxGradOverlayEnabled == true),
                      fxItem('pattern_overlay', 'Pattern Overlay...', s?.fxPatternOverlayEnabled == true),
                      fxItem('outer_glow', 'Outer Glow...', s?.fxOuterGlowEnabled == true),
                      fxItem('drop_shadow', 'Drop Shadow...', s?.dropShadowEnabled == true),
                      if (s != null && (s.hasAnyFx || _copiedLayerStyle != null))
                        const PopupMenuDivider(height: 6),
                      if (s != null && s.hasAnyFx)
                        const PopupMenuItem<String>(
                          value: 'copy_fx',
                          height: 28,
                          child: Text('Copy Layer Style',
                              style: TextStyle(fontSize: 10.5, color: _proTextMuted)),
                        ),
                      if (_copiedLayerStyle != null)
                        const PopupMenuItem<String>(
                          value: 'paste_fx',
                          height: 28,
                          child: Text('Paste Layer Style',
                              style: TextStyle(fontSize: 10.5, color: _proAccentLight)),
                        ),
                      if (s != null && s.hasAnyFx)
                        const PopupMenuItem<String>(
                          value: 'clear_fx',
                          height: 28,
                          child: Text('Clear All Styles',
                              style: TextStyle(fontSize: 10.5, color: _proDanger)),
                        ),
                    ];
                  },
                  child: Container(
                    width: 26,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: (sel != null && sel.hasAnyFx)
                          ? _proAccent.withAlpha(55)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: (sel != null && sel.hasAnyFx)
                            ? _proAccentLight
                            : Colors.transparent,
                      ),
                    ),
                    child: Text(
                      'fx',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: (sel == null || sel.type == 'adjustment')
                            ? _proTextDim.withAlpha(110)
                            : ((sel.hasAnyFx)
                                ? _proAccentLight
                                : _proText),
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Add Adjustment Layer (Brightness, Hue/Sat, Levels, Color)',
                  color: _proBgPanel,
                  onSelected: _addAdjustmentLayer,
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'brightness_contrast',
                      height: 30,
                      child: Text('Brightness / Contrast',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'hue_saturation',
                      height: 30,
                      child: Text('Hue / Saturation',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'color_balance',
                      height: 30,
                      child: Text('Color Balance (RGB)',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'curves_levels',
                      height: 30,
                      child: Text('Curves / Levels',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                    PopupMenuItem(
                      value: 'solid_color',
                      height: 30,
                      child: Text('Solid Color Fill',
                          style: TextStyle(fontSize: 11, color: _proText)),
                    ),
                  ],
                  child: const SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(Icons.contrast_rounded,
                        size: 14.5, color: _proTextMuted),
                  ),
                ),
                _layerIconBtn(
                  Icons.inventory_2_outlined,
                  sel != null && sel.type == 'smart_object'
                      ? 'Unpack Smart Object'
                      : 'Convert Selected to Smart Object (${_sc('layer_smart_object')})',
                  selCount == 0 ? null : _convertSelectedToSmartObject,
                  color: (sel != null && sel.type == 'smart_object')
                      ? _proAccentLight
                      : null,
                ),
                _layerIconBtn(
                  Icons.masks_outlined,
                  'Add / Paint Layer Mask (${_sc('layer_toggle_mask')})',
                  (sel == null || sel.type == 'group')
                      ? null
                      : () => _addOrToggleLayerMask(),
                ),
                _layerIconBtn(
                  Icons.subdirectory_arrow_right_rounded,
                  sel != null && sel.clippedToBelow
                      ? 'Release Clipping Mask (${_sc('layer_clipping_mask')} or Alt+Click between layers)'
                      : 'Create Clipping Mask (${_sc('layer_clipping_mask')} or Alt+Click between layers)',
                  (sel != null &&
                          (_canClipLayerToBelow(sel) || sel.clippedToBelow))
                      ? () => _toggleClippingMask(sel)
                      : null,
                  color: (sel != null && sel.clippedToBelow)
                      ? _proAccentLight
                      : null,
                ),
                _layerIconBtn(
                  Icons.arrow_upward_rounded,
                  'Move Layer Up',
                  (sel == null || _layers.indexOf(sel) >= _layers.length - 1)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo('Move Layer Up');
                          _set(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx + 1, item);
                            _sanitizeClippingMasks();
                          });
                          _scheduleCanvasTick();
                        },
                ),
                _layerIconBtn(
                  Icons.arrow_downward_rounded,
                  'Move Layer Down',
                  (sel == null || _layers.indexOf(sel) <= 0)
                      ? null
                      : () {
                          final idx = _layers.indexOf(sel);
                          _pushUndo('Move Layer Down');
                          _set(() {
                            final item = _layers.removeAt(idx);
                            _layers.insert(idx - 1, item);
                            _sanitizeClippingMasks();
                          });
                          _scheduleCanvasTick();
                        },
                ),
                _layerIconBtn(
                  Icons.copy_outlined,
                  'Duplicate Selected Layer (${_sc('layer_duplicate')})',
                  (sel == null || sel.type == 'group')
                      ? null
                      : _duplicateSelectedLayer,
                ),
                DragTarget<String>(
                  onWillAcceptWithDetails: (_) {
                    if (!_trashHoverActive) {
                      _set(() => _trashHoverActive = true);
                    }
                    return true;
                  },
                  onLeave: (_) {
                    if (_trashHoverActive) {
                      _set(() => _trashHoverActive = false);
                    }
                  },
                  onAcceptWithDetails: (details) {
                    _set(() {
                      _trashHoverActive = false;
                      _draggingLayerId = null;
                      _dragHoverLayerId = null;
                      _dragHoverPlacement = null;
                    });
                    _deleteDraggedLayerOrMask(details.data);
                  },
                  builder: (_, candidateData, __) {
                    final isHot = _trashHoverActive || candidateData.isNotEmpty;
                    return Tooltip(
                      message: isHot
                          ? 'Drop here to Delete!'
                          : ((_editingMask && sel != null && sel.hasMask)
                              ? 'Delete Layer Mask ONLY • Or Drag any Layer / Mask here!'
                              : (selCount > 1
                                  ? 'Delete $selCount Selected Layers • Or Drag any Layer / Mask here!'
                                  : 'Delete Selected Layer • Or Drag any Layer / Mask here!')),
                      child: InkWell(
                        onTap: selCount == 0
                            ? null
                            : () {
                                if (_editingMask && sel != null && sel.hasMask) {
                                  _deleteLayerMaskOnly(sel);
                                } else {
                                  _deleteSelectedLayers();
                                }
                              },
                        borderRadius: BorderRadius.circular(5),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 110),
                          width: isHot ? 32 : 26,
                          height: 24,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: isHot
                                ? _proDanger
                                : (_draggingLayerId != null
                                    ? _proDanger.withAlpha(48)
                                    : Colors.transparent),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: isHot
                                  ? Colors.white
                                  : (_draggingLayerId != null
                                      ? _proDanger
                                      : Colors.transparent),
                              width: isHot ? 1.4 : 1.0,
                            ),
                          ),
                          child: Icon(
                            (_editingMask && sel != null && sel.hasMask && !isHot)
                                ? Icons.layers_clear_outlined
                                : Icons.delete_outline_rounded,
                            size: isHot ? 16.5 : 14.5,
                            color: isHot
                                ? Colors.white
                                : (selCount == 0
                                    ? _proTextDim.withAlpha(110)
                                    : _proDanger),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
          if (_isOsFileDragging && _isOsDragOverLayers)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: _proAccent.withAlpha(48),
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      margin: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: _proBgHeader.withAlpha(242),
                        borderRadius: BorderRadius.circular(8),
                        border:
                            Border.all(color: _proAccentLight, width: 1.5),
                      ),
                      child: const Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.layers_outlined,
                              size: 26, color: _proAccentLight),
                          SizedBox(height: 6),
                          Text(
                            'Drop to Add Layers',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          SizedBox(height: 2),
                          Text(
                            '1 or 100+ Images • Transform & Enter',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 9.2,
                              color: _proTextMuted,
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
    );
  }

  Widget _layerIconBtn(IconData icon, String tip, VoidCallback? onTap,
      {Color? color}) {
    return Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 24,
          height: 24,
          child: Icon(
            icon,
            size: 15,
            color: onTap == null
                ? _proTextDim.withAlpha(100)
                : (color ?? _proTextMuted),
          ),
        ),
      ),
    );
  }

  /// Unified Photoshop-Style Contextual Task Bar with Embedded Gemini AI Generate / Edit / FX!
}
