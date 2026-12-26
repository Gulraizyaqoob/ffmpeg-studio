import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../models/text_motion_presets.dart';
import '../services/text_motion_engine.dart';
import 'color_picker_dialog.dart';

/// Quick News Ticker Strip (پٹی) Builder + 276+ Animated Motion Text Presets Browser
/// Lives inside the Text Tab so users can add Lower Thirds, News Tickers (Urdu RTL & English LTR),
/// Name Tags, Chapter Reveals, Start/Intro Titles, End Screens, Kinetic, Typewriter, Neon & Promo text in 1 click!
class TextMotionBrowserPanel extends StatefulWidget {
  final bool isProcessing;
  final bool hasSelectedTextLayer;
  final String? selectedAnimId;
  final void Function(TextMotionPreset preset, {required bool applyToSelected})
      onPickPreset;
  final void Function({
    required String text,
    required String badge,
    required String direction,
    required String position,
    required double speed,
    required String presetId,
  }) onAddQuickTicker;

  const TextMotionBrowserPanel({
    super.key,
    required this.isProcessing,
    required this.hasSelectedTextLayer,
    this.selectedAnimId,
    required this.onPickPreset,
    required this.onAddQuickTicker,
  });

  @override
  State<TextMotionBrowserPanel> createState() => _TextMotionBrowserPanelState();
}

class _TextMotionBrowserPanelState extends State<TextMotionBrowserPanel> {
  // Quick News Ticker Strip (پٹی) state
  final TextEditingController _tickerTextCtrl = TextEditingController(
    text: 'اہم ترین خبر: ویڈیو کو لائک اور چینل کو سبسکرائب ضرور کریں!',
  );
  final TextEditingController _tickerBadgeCtrl =
      TextEditingController(text: 'تازہ ترین');
  String _tickerDir = 'auto'; // 'auto' | 'rtl' | 'ltr'
  String _tickerPos = 'bottom'; // 'bottom' | 'top'
  double _tickerSpeed = 165.0;
  String _tickerPresetId = 'tk_urdu_breaking';

  // 276+ Motion Presets Browser state
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedCat = 'all';

  @override
  void dispose() {
    _tickerTextCtrl.dispose();
    _tickerBadgeCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _applyTickerPresetDefaults(String presetId) {
    final p = TextMotionLibrary.byId(presetId);
    if (p == null) return;
    setState(() {
      _tickerPresetId = presetId;
      _tickerPos = p.tickerPosition;
      _tickerSpeed = p.tickerSpeed;
      _tickerDir = p.tickerDirection;
      _tickerBadgeCtrl.text = p.sampleBadge;
      if (_tickerTextCtrl.text.trim().isEmpty ||
          TextMotionLibrary.allPresets
              .any((x) => x.isTicker && x.sampleTitle == _tickerTextCtrl.text.trim())) {
        _tickerTextCtrl.text = p.sampleTitle;
      }
    });
  }

  void _openFullGalleryDialog() {
    String dlgCat = _selectedCat;
    final dlgSearch = TextEditingController(text: _searchCtrl.text);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: StudioTheme.current.bgPanel,
        insetPadding: const EdgeInsets.all(22),
        child: SizedBox(
          width: 1020,
          height: 690,
          child: StatefulBuilder(
            builder: (ctx, setDlg) {
              final items = TextMotionLibrary.filter(
                category: dlgCat,
                query: dlgSearch.text,
              );
              return Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.animation_rounded,
                            size: 18, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 8),
                        Text(
                          'Motion Text & Animation Studio (${TextMotionLibrary.allPresets.length} Presets)',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        if (widget.hasSelectedTextLayer)
                          Container(
                            margin: const EdgeInsets.only(right: 10),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withAlpha(32),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Text(
                              'Tip: Click "+ New" or "Apply" to Selected Text',
                              style: TextStyle(
                                fontSize: 10.5,
                                color: Color(0xFF4ADE80),
                              ),
                            ),
                          ),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dlgSearch,
                            style: const TextStyle(fontSize: 12),
                            decoration: const InputDecoration(
                              isDense: true,
                              hintText:
                                  'Search 276+ animations (lower third, ticker, urdu, chapter, glitch, intro, outro, neon)...',
                              prefixIcon: Icon(Icons.search_rounded, size: 16),
                            ),
                            onChanged: (_) => setDlg(() {}),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Showing ${items.length}',
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.white60),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final c in TextMotionLibrary.categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: ChoiceChip(
                                label: Text(c.label,
                                    style: const TextStyle(fontSize: 11)),
                                selected: dlgCat == c.id,
                                selectedColor: const Color(0xFF06B6D4),
                                onSelected: (_) => setDlg(() => dlgCat = c.id),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 1.38,
                        ),
                        itemCount: items.length,
                        itemBuilder: (_, idx) => _AnimatedPresetCard(
                          preset: items[idx],
                          isActive: widget.selectedAnimId == items[idx].id,
                          showApplyBtn: widget.hasSelectedTextLayer,
                          onAddNew: () {
                            widget.onPickPreset(items[idx],
                                applyToSelected: false);
                            Navigator.pop(ctx);
                          },
                          onApplySelected: () {
                            widget.onPickPreset(items[idx],
                                applyToSelected: true);
                            Navigator.pop(ctx);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ).then((_) => dlgSearch.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final tickerPresets =
        TextMotionLibrary.allPresets.where((p) => p.isTicker).toList();
    final filtered = TextMotionLibrary.filter(
      category: _selectedCat,
      query: _searchCtrl.text,
    );
    final isRtlPreview = _tickerDir == 'rtl' ||
        (_tickerDir == 'auto' &&
            TextMotionRenderer.hasRtlChars(_tickerTextCtrl.text));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // =====================================================================
        // 1. NEWS TICKER / SCROLLING STRIP (پٹی) QUICK BUILDER
        // =====================================================================
        Container(
          padding: const EdgeInsets.all(8),
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFEF4444).withAlpha(110)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.subtitles_rounded,
                      size: 14, color: Color(0xFFFACC15)),
                  const SizedBox(width: 5),
                  const Expanded(
                    child: Text(
                      'News Ticker Strip (چلتی پٹی • Urdu & English)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFACC15),
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withAlpha(42),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      isRtlPreview ? 'R → L (اردو)' : 'L → R (EN)',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFFCA5A5),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Style Picker Dropdown (24 Ticker Strip Styles)
              DropdownButtonFormField<String>(
                value: tickerPresets.any((p) => p.id == _tickerPresetId)
                    ? _tickerPresetId
                    : tickerPresets.first.id,
                isDense: true,
                isExpanded: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 11, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Ticker Strip Theme (24 Styles)',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                ),
                items: [
                  for (final tp in tickerPresets)
                    DropdownMenuItem(
                      value: tp.id,
                      child: Text(tp.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: widget.isProcessing
                    ? null
                    : (v) {
                        if (v != null) _applyTickerPresetDefaults(v);
                      },
              ),
              const SizedBox(height: 6),
              // Scrolling Headline Input
              TextField(
                controller: _tickerTextCtrl,
                maxLines: 2,
                textDirection: isRtlPreview ? TextDirection.rtl : TextDirection.ltr,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Scrolling Strip Text (پٹی کا ٹیکسٹ)',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 6),
              // Badge + Position row
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _tickerBadgeCtrl,
                      textDirection:
                          TextMotionRenderer.hasRtlChars(_tickerBadgeCtrl.text)
                              ? TextDirection.rtl
                              : TextDirection.ltr,
                      style: const TextStyle(fontSize: 11),
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'Badge (تازہ ترین / LIVE)',
                      ),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<String>(
                      value: _tickerPos,
                      isDense: true,
                      dropdownColor: th.bgPanel,
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Edge',
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'bottom', child: Text('Bottom')),
                        DropdownMenuItem(value: 'top', child: Text('Top')),
                      ],
                      onChanged: widget.isProcessing
                          ? null
                          : (v) => setState(() => _tickerPos = v ?? 'bottom'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              // Direction Buttons (Auto / Right->Left / Left->Right)
              Row(
                children: [
                  for (final opt in const [
                    (id: 'auto', label: 'Auto (UR← EN→)'),
                    (id: 'rtl', label: '← R-to-L'),
                    (id: 'ltr', label: 'L-to-R →'),
                  ])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: InkWell(
                          onTap: widget.isProcessing
                              ? null
                              : () => setState(() => _tickerDir = opt.id),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 4.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _tickerDir == opt.id
                                  ? const Color(0xFF06B6D4).withAlpha(48)
                                  : th.bgPanel,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _tickerDir == opt.id
                                    ? const Color(0xFF22D3EE)
                                    : th.border,
                              ),
                            ),
                            child: Text(
                              opt.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: _tickerDir == opt.id
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _tickerDir == opt.id
                                    ? const Color(0xFF67E8F9)
                                    : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    'Scroll Speed: ${_tickerSpeed.round()} px/s',
                    style: const TextStyle(fontSize: 10, color: Colors.white70),
                  ),
                  Expanded(
                    child: Slider(
                      value: _tickerSpeed,
                      min: 60,
                      max: 360,
                      activeColor: const Color(0xFFFACC15),
                      onChanged: widget.isProcessing
                          ? null
                          : (v) => setState(() => _tickerSpeed = v),
                    ),
                  ),
                ],
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: widget.isProcessing
                    ? null
                    : () => widget.onAddQuickTicker(
                          text: _tickerTextCtrl.text.trim(),
                          badge: _tickerBadgeCtrl.text.trim(),
                          direction: _tickerDir,
                          position: _tickerPos,
                          speed: _tickerSpeed,
                          presetId: _tickerPresetId,
                        ),
                icon: const Icon(Icons.add_box_rounded, size: 15),
                label: const Text(
                  '+ Add Scrolling News Strip (پٹی) to Timeline',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),

        // =====================================================================
        // 2. 276+ ANIMATED TEXT PRESETS BROWSER
        // =====================================================================
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 11),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search 276+ animations (lower third, chapter, intro...)',
                  prefixIcon: const Icon(Icons.search_rounded, size: 13.5),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? InkWell(
                          onTap: () {
                            _searchCtrl.clear();
                            setState(() {});
                          },
                          child: const Icon(Icons.close_rounded, size: 13),
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'Open Full-Screen 276+ Text Animation Gallery',
              child: InkWell(
                onTap: _openFullGalleryDialog,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(36),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                        color: const Color(0xFF22D3EE).withAlpha(130)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.open_in_full_rounded,
                          size: 12, color: Color(0xFF67E8F9)),
                      SizedBox(width: 3),
                      Text(
                        'All 276',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF67E8F9),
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

        // Category Filter Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in TextMotionLibrary.categories)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    onTap: () => setState(() => _selectedCat = c.id),
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 7, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: _selectedCat == c.id
                            ? const Color(0xFFA855F7).withAlpha(55)
                            : th.bgInput,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _selectedCat == c.id
                              ? const Color(0xFFC084FC)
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
                              ? Colors.white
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

        // Live Animated Preview Grid (Compact 2-Col inside sidebar)
        SizedBox(
          height: 310,
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'No matching text animations.',
                    style: TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 6,
                    mainAxisSpacing: 6,
                    childAspectRatio: 1.24,
                  ),
                  itemCount: filtered.length,
                  itemBuilder: (_, idx) => _AnimatedPresetCard(
                    preset: filtered[idx],
                    isActive: widget.selectedAnimId == filtered[idx].id,
                    showApplyBtn: widget.hasSelectedTextLayer,
                    onAddNew: () => widget.onPickPreset(filtered[idx],
                        applyToSelected: false),
                    onApplySelected: () => widget.onPickPreset(filtered[idx],
                        applyToSelected: true),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Interactive Animated Mini-Card that plays the motion preview smoothly on hover!
class _AnimatedPresetCard extends StatefulWidget {
  final TextMotionPreset preset;
  final bool isActive;
  final bool showApplyBtn;
  final VoidCallback onAddNew;
  final VoidCallback onApplySelected;

  const _AnimatedPresetCard({
    required this.preset,
    required this.isActive,
    required this.showApplyBtn,
    required this.onAddNew,
    required this.onApplySelected,
  });

  @override
  State<_AnimatedPresetCard> createState() => _AnimatedPresetCardState();
}

class _AnimatedPresetCardState extends State<_AnimatedPresetCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  bool _hovering = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _onHover(bool enter) {
    setState(() => _hovering = enter);
    if (enter) {
      _ctrl.repeat();
    } else {
      _ctrl.stop();
      _ctrl.value = 0.45;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.preset;
    final th = StudioTheme.current;
    final spec = MotionTextSpec(
      text: p.sampleTitle,
      xPos: 0.50,
      yPos: p.isTicker ? (p.tickerPosition == 'top' ? 0.16 : 0.78) : 0.50,
      fontSize: p.isTicker ? 74 : (p.fontSize * 1.45).round().clamp(52, 115),
      colorHex: p.textColor,
      align: p.align,
      letterSpacing: p.letterSpacing,
      lineSpacing: 1.2,
      bgOpacity: p.bgOpacity,
      isBold: p.isBold,
      style: LayerStyle(
        hasBackground: p.hasBg,
        bgColor: p.bgColor,
        bgCornerRadius: p.cornerRadius,
        hasStroke: p.hasStroke,
        strokeColor: p.strokeColor,
        strokeWidth: p.strokeWidth,
        hasShadow: p.hasShadow,
        isItalic: p.isItalic,
        isRtl: p.isRtl,
        textAnimId: p.id,
        textSubtitle: p.sampleSubtitle,
        textBadge: p.sampleBadge,
        accentColor: p.accentColor,
        accentColor2: p.accentColor2,
        tickerEnabled: p.isTicker,
        tickerDirection: p.tickerDirection,
        tickerSpeed: p.tickerSpeed * 1.6,
        tickerHeight: 260,
        tickerPosition: p.tickerPosition,
      ),
    );

    return MouseRegion(
      onEnter: (_) => _onHover(true),
      onExit: (_) => _onHover(false),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF070B14),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(
            color: widget.isActive
                ? const Color(0xFF22D3EE)
                : (_hovering ? const Color(0xFFA855F7) : th.border),
            width: widget.isActive || _hovering ? 1.3 : 1.0,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: widget.onAddNew,
                child: AnimatedBuilder(
                  animation: _ctrl,
                  builder: (_, __) {
                    final tSec = _hovering ? (_ctrl.value * 2.4) : 1.05;
                    return CustomPaint(
                      painter: MotionTextPainter(
                        spec: spec,
                        localSec: tSec,
                        durationSec: 2.6,
                        skipExit: true,
                      ),
                    );
                  },
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(5, 3, 5, 3.5),
              color: th.bgPanel,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 2.5),
                  Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: widget.onAddNew,
                          borderRadius: BorderRadius.circular(3.5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 2.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: const Color(0xFF06B6D4).withAlpha(42),
                              borderRadius: BorderRadius.circular(3.5),
                            ),
                            child: const Text(
                              '+ Add',
                              style: TextStyle(
                                fontSize: 9,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF67E8F9),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (widget.showApplyBtn) ...[
                        const SizedBox(width: 3),
                        Expanded(
                          child: InkWell(
                            onTap: widget.onApplySelected,
                            borderRadius: BorderRadius.circular(3.5),
                            child: Container(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 2.5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFA855F7).withAlpha(48),
                                borderRadius: BorderRadius.circular(3.5),
                              ),
                              child: const Text(
                                'Apply',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFE9D5FF),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
