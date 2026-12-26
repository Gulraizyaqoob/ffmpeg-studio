import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/asset_library_service.dart';
import 'color_picker_dialog.dart';

/// Tagged Local Asset Library panel for indexing local SFX, B-Roll, Fonts & Music
/// with `mood`, `category`, and `licenseSafe` metadata tags.
class AssetLibraryPanel extends StatefulWidget {
  final bool isProcessing;
  final Future<void> Function(LocalAssetItem item) onUseAsset;
  final void Function(String status)? onStatus;

  const AssetLibraryPanel({
    super.key,
    required this.isProcessing,
    required this.onUseAsset,
    this.onStatus,
  });

  @override
  State<AssetLibraryPanel> createState() => _AssetLibraryPanelState();
}

class _AssetLibraryPanelState extends State<AssetLibraryPanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  LocalAssetKind? _filterKind; // null = All
  bool _licenseSafeOnly = false;
  bool _indexing = false;

  @override
  void initState() {
    super.initState();
    AssetLibraryService.ensureLoaded();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _addFolderDialog() async {
    final pickedDir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Select Local Asset Folder (SFX, B-Roll, Fonts or Music)',
    );
    if (pickedDir == null || !mounted) return;

    LocalAssetKind chosenKind = _filterKind ?? LocalAssetKind.sfx;
    String chosenMood = 'neutral';
    bool defaultSafe = true;
    final catCtrl = TextEditingController(text: 'general');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: const Text(
            'Index Local Asset Folder',
            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          content: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  pickedDir,
                  style: const TextStyle(fontSize: 10.5, color: Colors.white70),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<LocalAssetKind>(
                  value: chosenKind,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Asset Type',
                    isDense: true,
                  ),
                  items: LocalAssetKind.values
                      .map((k) => DropdownMenuItem(
                            value: k,
                            child: Text(k.label),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => chosenKind = v);
                  },
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: chosenMood,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Default Mood Tag',
                    isDense: true,
                  ),
                  items: AssetLibraryService.moodPresets
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => chosenMood = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: catCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Default Category (e.g. whoosh, nature, nasheed)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                StudioCompactToggle(
                  label: 'License-Safe / Royalty-Free (Copyright Safe)',
                  value: defaultSafe,
                  activeColor: const Color(0xFF10B981),
                  onChanged: (v) => setDlg(() => defaultSafe = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Index Folder'),
            ),
          ],
        ),
      ),
    );

    final catVal = catCtrl.text.trim().isEmpty ? 'general' : catCtrl.text.trim();
    catCtrl.dispose();

    if (confirmed != true || !mounted) return;
    setState(() => _indexing = true);
    final total = await AssetLibraryService.addFolderAndIndex(
      IndexedAssetFolder(
        path: pickedDir,
        kind: chosenKind,
        defaultMood: chosenMood,
        defaultCategory: catVal,
        defaultLicenseSafe: defaultSafe,
      ),
    );
    if (!mounted) return;
    setState(() => _indexing = false);
    widget.onStatus?.call(
      'Indexed "${p.basename(pickedDir)}" (${chosenKind.label}) • $total total local assets ready.',
    );
  }

  Future<void> _reindexAll() async {
    if (_indexing) return;
    setState(() => _indexing = true);
    final total = await AssetLibraryService.reindexAllFolders();
    if (!mounted) return;
    setState(() => _indexing = false);
    widget.onStatus?.call('Re-indexed Local Asset Library ($total assets).');
  }

  Future<void> _editAssetTagsDialog(LocalAssetItem item) async {
    String mood = AssetLibraryService.moodPresets.contains(item.mood)
        ? item.mood
        : 'neutral';
    bool safe = item.licenseSafe;
    final catCtrl = TextEditingController(text: item.category);
    final tagsCtrl = TextEditingController(text: item.tags.join(', '));

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Text(
            'Edit Tags: ${item.name}',
            style: const TextStyle(fontSize: 13),
            overflow: TextOverflow.ellipsis,
          ),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: mood,
                  isDense: true,
                  dropdownColor: StudioTheme.current.bgPanel,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: const InputDecoration(labelText: 'Mood', isDense: true),
                  items: AssetLibraryService.moodPresets
                      .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlg(() => mood = v);
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: catCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(labelText: 'Category', isDense: true),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tagsCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Tags (comma-separated)',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 8),
                StudioCompactToggle(
                  label: 'License-Safe (AI may auto-select)',
                  value: safe,
                  activeColor: const Color(0xFF10B981),
                  onChanged: (v) => setDlg(() => safe = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    final newCat = catCtrl.text.trim().isEmpty ? 'general' : catCtrl.text.trim();
    final newTags = tagsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    catCtrl.dispose();
    tagsCtrl.dispose();

    if (ok == true && mounted) {
      AssetLibraryService.updateAssetMetadata(
        item.id,
        mood: mood,
        category: newCat,
        licenseSafe: safe,
        tags: newTags,
      );
      setState(() {});
    }
  }

  Widget _kindChip(LocalAssetKind? kind, String label) {
    final active = _filterKind == kind;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 10)),
      selected: active,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => setState(() => _filterKind = kind),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final folders = AssetLibraryService.listFolders();
    final items = AssetLibraryService.listAssets(
      kind: _filterKind,
      licenseSafeOnly: _licenseSafeOnly,
      query: _searchCtrl.text,
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.42),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(
            Icons.folder_special_rounded,
            size: 16,
            color: Color(0xFF34D399),
          ),
          title: Row(
            children: [
              const Expanded(
                child: Text(
                  'Tagged Local Asset Library',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${items.length} ASSETS',
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF34D399),
                  ),
                ),
              ),
            ],
          ),
          children: [
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (_indexing || widget.isProcessing)
                        ? null
                        : _addFolderDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF059669),
                    ),
                    icon: const Icon(Icons.create_new_folder_rounded, size: 14),
                    label: const Text(
                      'Add Folder',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: (_indexing || folders.isEmpty) ? null : _reindexAll,
                  icon: const Icon(Icons.refresh_rounded, size: 14),
                  label: Text(
                    _indexing ? 'Scanning...' : 'Rescan',
                    style: const TextStyle(fontSize: 10.5),
                  ),
                ),
              ],
            ),
            if (folders.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final f in folders)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: th.bgInput,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: th.borderStrong),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${f.kind.label}: ${p.basename(f.path)}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              color: Colors.white70,
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: () {
                              AssetLibraryService.removeFolder(f.path, f.kind);
                              setState(() {});
                            },
                            child: const Icon(
                              Icons.close_rounded,
                              size: 12,
                              color: Colors.white54,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                _kindChip(null, 'All'),
                _kindChip(LocalAssetKind.sfx, 'SFX'),
                _kindChip(LocalAssetKind.broll, 'B-Roll'),
                _kindChip(LocalAssetKind.music, 'Music'),
                _kindChip(LocalAssetKind.font, 'Fonts'),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    style: const TextStyle(fontSize: 11, color: Colors.white),
                    decoration: const InputDecoration(
                      hintText: 'Filter by mood, category, name...',
                      hintStyle: TextStyle(fontSize: 10, color: Colors.white38),
                      prefixIcon: Icon(Icons.search_rounded, size: 14),
                      isDense: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 6),
                StudioCompactToggle(
                  label: 'Safe Only',
                  value: _licenseSafeOnly,
                  activeColor: const Color(0xFF10B981),
                  onChanged: (v) => setState(() => _licenseSafeOnly = v),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'Add local SFX, B-Roll, Music, or Font folders so the AI agent can pick varied, copyright-safe assets.',
                  style: TextStyle(fontSize: 10, color: Colors.white54),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: items.length > 40 ? 40 : items.length,
                  separatorBuilder: (_, __) =>
                      const Divider(height: 6, color: Color(0xFF1E293B)),
                  itemBuilder: (_, idx) {
                    final it = items[idx];
                    return Row(
                      children: [
                        InkWell(
                          onTap: () {
                            AssetLibraryService.updateAssetMetadata(
                              it.id,
                              licenseSafe: !it.licenseSafe,
                            );
                            setState(() {});
                          },
                          child: Tooltip(
                            message: it.licenseSafe
                                ? 'License-Safe (click to mark unchecked)'
                                : 'Unverified License (click to mark safe)',
                            child: Icon(
                              it.licenseSafe
                                  ? Icons.verified_user_rounded
                                  : Icons.gpp_maybe_rounded,
                              size: 14,
                              color: it.licenseSafe
                                  ? const Color(0xFF34D399)
                                  : Colors.amberAccent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.name,
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.white,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${it.kind.label} • ${it.mood} • ${it.category}',
                                style: const TextStyle(
                                  fontSize: 9,
                                  color: Colors.white54,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Edit Metadata Tags',
                          onPressed: () => _editAssetTagsDialog(it),
                          icon: const Icon(
                            Icons.sell_outlined,
                            size: 13.5,
                            color: Colors.white60,
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 24,
                            minHeight: 24,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Use on Timeline',
                          onPressed: widget.isProcessing
                              ? null
                              : () => widget.onUseAsset(it),
                          icon: const Icon(
                            Icons.add_circle_rounded,
                            size: 16,
                            color: Color(0xFF22D3EE),
                          ),
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 26,
                            minHeight: 26,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
