import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/sticker_presets.dart';
import '../services/sticker_renderer.dart';
import 'color_picker_dialog.dart';
import 'image_studio_stock_panel.dart';

/// Stickers Studio Card for the Video Tab:
/// - 72+ Built-in HD Vector Stickers (Subscribe, Sale Now, Buy Now, New Arrival, Mega Sale,
///   Social Badges, Arrows, Viral/News & Islamic/Urdu Stickers) — 100% Instant & Offline!
/// - Optional Custom Text Override + Entrance Animation (Pop / Pulse / Slide / Static)
/// - Plus Online 200,000+ Iconify Icon Sticker Search!
class StickersStudioCard extends StatefulWidget {
  final bool isProcessing;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(
    String pngPath, {
    required String label,
    required String animMode,
    StudioStickerPreset? stickerPreset,
    String? customPrimaryText,
    String? customSecondaryText,
  }) onStickerReady;

  const StickersStudioCard({
    super.key,
    required this.isProcessing,
    required this.onStatusUpdate,
    required this.onStickerReady,
  });

  @override
  State<StickersStudioCard> createState() => _StickersStudioCardState();
}

class _StickersStudioCardState extends State<StickersStudioCard> {
  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _customTextCtrl = TextEditingController();
  final TextEditingController _customSubTextCtrl = TextEditingController();
  String _selectedCat = 'all';
  String _animMode = 'pop'; // 'pop' | 'pulse' | 'slide' | 'none'
  bool _onlineIconsMode = false;
  bool _isSearchingIcons = false;
  Color _iconTint = const Color(0xFFFACC15);
  List<StockMediaItem> _iconResults = [];

  @override
  void dispose() {
    _searchCtrl.dispose();
    _customTextCtrl.dispose();
    _customSubTextCtrl.dispose();
    super.dispose();
  }

  Future<void> _addBuiltInSticker(StudioStickerPreset preset) async {
    if (widget.isProcessing) return;
    widget.onStatusUpdate(true, 'Rendering HD sticker: ${preset.name}...', 0.35);
    try {
      final customTxt = _customTextCtrl.text.trim();
      final customSub = _customSubTextCtrl.text.trim();
      final pngPath = await StickerRenderer.renderStickerToPngFile(
        preset,
        customText: customTxt.isNotEmpty ? customTxt : null,
        customSubText: customSub.isNotEmpty ? customSub : null,
      );
      if (!mounted) return;
      await widget.onStickerReady(
        pngPath,
        label: customTxt.isNotEmpty ? customTxt : preset.name,
        animMode: _animMode,
        stickerPreset: preset,
        customPrimaryText: customTxt.isNotEmpty ? customTxt : null,
        customSecondaryText: customSub.isNotEmpty ? customSub : null,
      );
      widget.onStatusUpdate(
        false,
        'Editable Sticker added on V2: ${preset.name} (Edit text & colors in Props!)',
        1.0,
      );
    } catch (e) {
      if (mounted) {
        widget.onStatusUpdate(false, 'Sticker Error: $e', 0.0);
      }
    }
  }

  Future<void> _searchOnlineIconStickers() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _isSearchingIcons = true;
      _iconResults = [];
    });
    try {
      final items = await StockMediaService.search(
        query: q,
        category: 'icons',
        page: 1,
      );
      if (!mounted) return;
      setState(() {
        _isSearchingIcons = false;
        _iconResults = items;
      });
    } catch (_) {
      if (mounted) setState(() => _isSearchingIcons = false);
    }
  }

  Future<void> _addOnlineIconSticker(StockMediaItem iconItem) async {
    if (widget.isProcessing || iconItem.iconifyId == null) return;
    widget.onStatusUpdate(true, 'Rendering Icon Sticker: ${iconItem.title}...', 0.3);
    try {
      final bytes = await PsSvgIconRenderer.renderIconToPngBytes(
        iconId: iconItem.iconifyId!,
        sizePx: 512,
        tintColor: _iconTint,
      );
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Could not render icon sticker.');
      }
      final appData = Platform.environment['LOCALAPPDATA'] ??
          Platform.environment['USERPROFILE'] ??
          Directory.systemTemp.path;
      final dir = Directory(p.join(appData, 'FFmpegStudioPro', 'stickers'));
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final safeName = iconItem.iconifyId!.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final outPath = p.join(
        dir.path,
        'icon_${safeName}_${_iconTint.value.toRadixString(16)}.png',
      );
      await File(outPath).writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await widget.onStickerReady(
        outPath,
        label: iconItem.title,
        animMode: _animMode,
      );
      widget.onStatusUpdate(false, 'Icon Sticker added on V2: ${iconItem.title}', 1.0);
    } catch (e) {
      if (mounted) widget.onStatusUpdate(false, 'Icon Sticker Error: $e', 0.0);
    }
  }

  void _openFullStickersGallery() {
    String dlgCat = _selectedCat;
    final dlgSearch = TextEditingController(text: _searchCtrl.text);

    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: StudioTheme.current.bgPanel,
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 960,
          height: 660,
          child: StatefulBuilder(
            builder: (ctx, setDlg) {
              final items = StudioStickerLibrary.filter(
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
                        const Icon(Icons.emoji_emotions_rounded,
                            size: 18, color: Color(0xFFFACC15)),
                        const SizedBox(width: 8),
                        Text(
                          'Stickers Studio (${StudioStickerLibrary.allStickers.length} HD Vector Stickers)',
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: () => Navigator.pop(ctx),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: dlgSearch,
                      style: const TextStyle(fontSize: 12),
                      decoration: const InputDecoration(
                        isDense: true,
                        hintText:
                            'Search stickers (subscribe, sale, buy now, new arrival, arrow, urdu)...',
                        prefixIcon: Icon(Icons.search_rounded, size: 16),
                      ),
                      onChanged: (_) => setDlg(() {}),
                    ),
                    const SizedBox(height: 8),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final c in StudioStickerLibrary.categories)
                            Padding(
                              padding: const EdgeInsets.only(right: 5),
                              child: ChoiceChip(
                                label: Text(c.label,
                                    style: const TextStyle(fontSize: 11)),
                                selected: dlgCat == c.id,
                                selectedColor: const Color(0xFFF59E0B),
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
                          crossAxisCount: 5,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 1.05,
                        ),
                        itemCount: items.length,
                        itemBuilder: (_, idx) => _buildStickerTile(
                          items[idx],
                          onTapOverride: () async {
                            Navigator.pop(ctx);
                            await _addBuiltInSticker(items[idx]);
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

  Widget _buildStickerTile(
    StudioStickerPreset s, {
    VoidCallback? onTapOverride,
  }) {
    final th = StudioTheme.current;
    return InkWell(
      onTap: widget.isProcessing
          ? null
          : (onTapOverride ?? () => _addBuiltInSticker(s)),
      borderRadius: BorderRadius.circular(7),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF0A0F1C),
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: th.border),
        ),
        padding: const EdgeInsets.all(4),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: s.widthPx / s.heightPx,
                  child: CustomPaint(
                    painter: StickerPreviewPainter(
                      preset: s,
                      textOverride: _customTextCtrl.text.trim().isNotEmpty
                          ? _customTextCtrl.text.trim()
                          : null,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 8.8,
                fontWeight: FontWeight.w600,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final filtered = StudioStickerLibrary.filter(
      category: _selectedCat,
      query: _searchCtrl.text,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Mode Switch: Built-in HD Stickers (72) vs Online 200k+ Icon Stickers
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _onlineIconsMode = false),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: !_onlineIconsMode
                        ? const Color(0xFFF59E0B).withAlpha(48)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: !_onlineIconsMode
                          ? const Color(0xFFFACC15)
                          : th.border,
                    ),
                  ),
                  child: Text(
                    'Pro Stickers (${StudioStickerLibrary.allStickers.length})',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: !_onlineIconsMode
                          ? const Color(0xFFFDE047)
                          : Colors.white60,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _onlineIconsMode = true),
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _onlineIconsMode
                        ? const Color(0xFF06B6D4).withAlpha(45)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _onlineIconsMode
                          ? const Color(0xFF22D3EE)
                          : th.border,
                    ),
                  ),
                  child: Text(
                    'Online Icons (200k+)',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: _onlineIconsMode
                          ? const Color(0xFF67E8F9)
                          : Colors.white60,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'Open Full-Screen Stickers Gallery',
              child: InkWell(
                onTap: _openFullStickersGallery,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: th.bgInput,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: th.border),
                  ),
                  child: const Icon(Icons.open_in_full_rounded,
                      size: 13, color: Colors.white70),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Search + Animation Entrance Selector
        Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 11),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _onlineIconsMode
                      ? 'Search icons (bell, fire, money, rocket...)'
                      : 'Search (subscribe, sale, buy now, new...)',
                  prefixIcon: const Icon(Icons.search_rounded, size: 13.5),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 26, minHeight: 26),
                ),
                onChanged: (_) {
                  if (!_onlineIconsMode) setState(() {});
                },
                onSubmitted: (_) {
                  if (_onlineIconsMode) _searchOnlineIconStickers();
                },
              ),
            ),
            const SizedBox(width: 4),
            if (_onlineIconsMode)
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF06B6D4),
                  foregroundColor: Colors.black,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                  minimumSize: Size.zero,
                ),
                onPressed: _isSearchingIcons ? null : _searchOnlineIconStickers,
                child: const Text('Go',
                    style:
                        TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              )
            else
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: _animMode,
                  isDense: true,
                  dropdownColor: th.bgPanel,
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                  decoration: const InputDecoration(
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'pop', child: Text('Pop In')),
                    DropdownMenuItem(value: 'pulse', child: Text('Pulse')),
                    DropdownMenuItem(value: 'slide', child: Text('Slide Up')),
                    DropdownMenuItem(value: 'none', child: Text('Static')),
                  ],
                  onChanged: (v) => setState(() => _animMode = v ?? 'pop'),
                ),
              ),
          ],
        ),

        if (!_onlineIconsMode) ...[
          const SizedBox(height: 5),
          // Optional Custom Line 1 & Line 2 Text Overrides (also live-editable in Props!)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _customTextCtrl,
                  style: const TextStyle(fontSize: 10.5),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Line 1 (Main text)',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: TextField(
                  controller: _customSubTextCtrl,
                  style: const TextStyle(fontSize: 10.5),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Line 2 (@handle / sub)',
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Category Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final c in StudioStickerLibrary.categories)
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
                              ? const Color(0xFFF59E0B).withAlpha(48)
                              : th.bgInput,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _selectedCat == c.id
                                ? const Color(0xFFFACC15)
                                : th.border,
                          ),
                        ),
                        child: Text(
                          c.label,
                          style: TextStyle(
                            fontSize: 9.8,
                            fontWeight: _selectedCat == c.id
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: _selectedCat == c.id
                                ? const Color(0xFFFDE047)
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

          // 3-Column HD Vector Sticker Grid
          SizedBox(
            height: 270,
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                crossAxisSpacing: 5,
                mainAxisSpacing: 5,
                childAspectRatio: 1.04,
              ),
              itemCount: filtered.length,
              itemBuilder: (_, idx) => _buildStickerTile(filtered[idx]),
            ),
          ),
        ] else ...[
          // Online 200k+ Iconify Sticker Mode
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: StudioColorSwatchButton(
                  label: 'Icon Color',
                  color: _iconTint,
                  enabled: !widget.isProcessing,
                  onColorPicked: (c) => setState(() => _iconTint = c),
                ),
              ),
              const SizedBox(width: 6),
              for (final q in const ['subscribe', 'sale', 'fire', 'arrow'])
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: InkWell(
                    onTap: () {
                      _searchCtrl.text = q;
                      _searchOnlineIconStickers();
                    },
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5.5, vertical: 3),
                      decoration: BoxDecoration(
                        color: th.bgInput,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: th.border),
                      ),
                      child: Text(q,
                          style: const TextStyle(
                              fontSize: 9.5, color: Colors.white70)),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 240,
            child: _isSearchingIcons
                ? const Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : _iconResults.isEmpty
                    ? const Center(
                        child: Text(
                          'Search 200,000+ free vector icon stickers above.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 10.5, color: Colors.white54),
                        ),
                      )
                    : GridView.builder(
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 5,
                          mainAxisSpacing: 5,
                        ),
                        itemCount: _iconResults.length,
                        itemBuilder: (_, idx) {
                          final it = _iconResults[idx];
                          return InkWell(
                            onTap: widget.isProcessing
                                ? null
                                : () => _addOnlineIconSticker(it),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0A0F1C),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: th.border),
                              ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: it.iconifyId == null
                                          ? Icon(Icons.auto_awesome_rounded,
                                              size: 20, color: _iconTint)
                                          : FutureBuilder<Uint8List?>(
                                              future: PsSvgIconRenderer
                                                  .renderIconToPngBytes(
                                                iconId: it.iconifyId!,
                                                sizePx: 96,
                                                tintColor: _iconTint,
                                              ),
                                              builder: (_, snap) {
                                                final b = snap.data;
                                                if (b == null || b.isEmpty) {
                                                  return Icon(
                                                    Icons.auto_awesome_rounded,
                                                    size: 18,
                                                    color: _iconTint
                                                        .withAlpha(140),
                                                  );
                                                }
                                                return Image.memory(
                                                  b,
                                                  fit: BoxFit.contain,
                                                );
                                              },
                                            ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      it.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                          fontSize: 8.2, color: Colors.white70),
                                    ),
                                  ],
                                ),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ],
    );
  }
}
