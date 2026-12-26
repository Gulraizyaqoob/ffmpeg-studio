import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/stock_video_service.dart';
import 'color_picker_dialog.dart';

/// In-App Multi-Site Free Stock Video Browser & Downloader for the Video Tab.
/// Supports Mixkit, Wikimedia, Archive.org, NASA (Zero API Key) + Pexels, Pixabay, Coverr (Optional Free Keys).
class StockVideoCard extends StatefulWidget {
  final bool isProcessing;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String path, {required bool asOverlayV2})
      onStockVideoReady;

  const StockVideoCard({
    super.key,
    required this.isProcessing,
    required this.onStatusUpdate,
    required this.onStockVideoReady,
  });

  @override
  State<StockVideoCard> createState() => _StockVideoCardState();
}

class _StockVideoCardState extends State<StockVideoCard> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedSource = 'all';
  String _orientation = 'all'; // all | landscape | portrait
  String _quality = 'hd'; // hd | sd
  bool _isSearching = false;
  bool _isDownloading = false;
  String? _downloadingId;
  int _page = 1;
  String _lastQuery = '';
  String _infoText = '';
  List<StockVideoItem> _results = [];

  static const List<String> _quickChips = [
    'Nature',
    'City Night',
    'Technology',
    'Ocean',
    'Coffee',
    'Business',
    'Drone',
    'Islamic',
    'Abstract',
    'Space',
  ];

  @override
  void initState() {
    super.initState();
    StockVideoKeys.ensureLoaded();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch({bool loadMore = false, String? overrideQuery}) async {
    final q = (overrideQuery ?? _searchCtrl.text).trim();
    if (q.isEmpty) {
      setState(() => _infoText = 'Enter a keyword (e.g. nature, city, business)...');
      return;
    }
    if (overrideQuery != null) {
      _searchCtrl.text = overrideQuery;
    }

    final nextPage = loadMore ? (_page + 1) : 1;
    setState(() {
      _isSearching = true;
      _infoText = loadMore
          ? 'Loading page $nextPage...'
          : 'Searching free stock videos for "$q"...';
      if (!loadMore) {
        _results = [];
        _page = 1;
        _lastQuery = q;
      }
    });

    try {
      final items = await StockVideoService.searchVideos(
        query: q,
        source: _selectedSource,
        orientation: _orientation,
        page: nextPage,
      );
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _page = nextPage;
        if (loadMore) {
          final seen = _results.map((e) => e.downloadUrl).toSet();
          for (final it in items) {
            if (seen.add(it.downloadUrl)) _results.add(it);
          }
        } else {
          _results = items;
        }
        _infoText = _results.isEmpty
            ? 'No clips found. Try simpler English words or add free Pexels/Pixabay keys.'
            : '${_results.length} free stock videos ready';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _infoText = 'Search error: $e';
      });
    }
  }

  Future<void> _downloadAndAdd(
    StockVideoItem item, {
    required bool asOverlayV2,
  }) async {
    if (widget.isProcessing || _isDownloading) return;
    setState(() {
      _isDownloading = true;
      _downloadingId = item.id;
    });
    widget.onStatusUpdate(
      true,
      'Downloading ${item.source} video: ${item.title}...',
      0.06,
    );

    try {
      final localPath = await StockVideoService.downloadStockVideo(
        item,
        quality: _quality,
        onProgress: (msg, prog) {
          widget.onStatusUpdate(true, msg, prog);
        },
      );
      if (!mounted) return;
      await widget.onStockVideoReady(localPath, asOverlayV2: asOverlayV2);
      widget.onStatusUpdate(
        false,
        'Added Stock Video (${asOverlayV2 ? "V2 B-Roll" : "V1 Timeline"}): ${p.basename(localPath)}',
        1.0,
      );
    } catch (e) {
      if (mounted) {
        widget.onStatusUpdate(false, 'Stock Video Error: $e', 0.0);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _downloadingId = null;
        });
      }
    }
  }

  Future<void> _openApiKeysDialog() async {
    StockVideoKeys.ensureLoaded(forceReload: true);
    final pexelsCtrl = TextEditingController(text: StockVideoKeys.pexelsKey);
    final pixabayCtrl = TextEditingController(text: StockVideoKeys.pixabayKey);
    final coverrCtrl = TextEditingController(text: StockVideoKeys.coverrKey);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.vpn_key_rounded, size: 17, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Stock Video Sites (Optional Free API Keys)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF22C55E).withAlpha(24),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFF22C55E).withAlpha(90)),
                  ),
                  child: const Text(
                    'Active right now with ZERO keys: Mixkit, Wikimedia Commons, Archive.org & NASA HD.\n'
                    'Add free API keys below to unlock millions of HD/4K clips from Pexels, Pixabay & Coverr!',
                    style: TextStyle(fontSize: 11, color: Colors.white70, height: 1.35),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pexelsCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Pexels API Key (Free at pexels.com/api)',
                    hintText: 'Paste free Pexels key...',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: pixabayCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Pixabay API Key (Free at pixabay.com/api/docs)',
                    hintText: 'Paste free Pixabay key...',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: coverrCtrl,
                  style: const TextStyle(fontSize: 11.5),
                  decoration: const InputDecoration(
                    labelText: 'Coverr API Key (Optional • api.coverr.co)',
                    hintText: 'Paste Coverr key...',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              StockVideoKeys.pexelsKey = pexelsCtrl.text.trim();
              StockVideoKeys.pixabayKey = pixabayCtrl.text.trim();
              StockVideoKeys.coverrKey = coverrCtrl.text.trim();
              StockVideoKeys.save();
              Navigator.pop(ctx, true);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Keys'),
          ),
        ],
      ),
    );
    pexelsCtrl.dispose();
    pixabayCtrl.dispose();
    coverrCtrl.dispose();
    if (saved == true && mounted) {
      setState(() {});
      if (_lastQuery.isNotEmpty) {
        _runSearch();
      }
    }
  }

  void _openFullScreenBrowser() {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: StudioTheme.current.bgPanel,
        insetPadding: const EdgeInsets.all(24),
        child: SizedBox(
          width: 980,
          height: 680,
          child: StatefulBuilder(
            builder: (ctx, setDlg) {
              Future<void> dlgSearch({bool more = false, String? q}) async {
                await _runSearch(loadMore: more, overrideQuery: q);
                if (ctx.mounted) setDlg(() {});
              }

              return Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.video_library_rounded,
                            size: 18, color: Color(0xFF22D3EE)),
                        const SizedBox(width: 8),
                        const Text(
                          'Stock Video Browser (Mixkit • Pexels • Pixabay • Coverr • Wikimedia • Archive • NASA)',
                          style: TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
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
                            controller: _searchCtrl,
                            style: const TextStyle(fontSize: 12.5),
                            decoration: const InputDecoration(
                              hintText:
                                  'Search stock videos (e.g. sunset beach, drone city, business laptop)...',
                              prefixIcon: Icon(Icons.search_rounded, size: 16),
                            ),
                            onSubmitted: (_) => dlgSearch(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: _isSearching ? null : () => dlgSearch(),
                          icon: const Icon(Icons.search_rounded, size: 15),
                          label: const Text('Search'),
                        ),
                        const SizedBox(width: 6),
                        OutlinedButton.icon(
                          onPressed: () async {
                            await _openApiKeysDialog();
                            if (ctx.mounted) setDlg(() {});
                          },
                          icon: const Icon(Icons.vpn_key_rounded, size: 14),
                          label: const Text('API Keys'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _buildSourceFilterBar(onChanged: () {
                      setDlg(() {});
                      if (_lastQuery.isNotEmpty) dlgSearch();
                    }),
                    const SizedBox(height: 8),
                    Expanded(
                      child: _results.isEmpty
                          ? Center(
                              child: Text(
                                _isSearching
                                    ? 'Searching stock video libraries...'
                                    : (_infoText.isEmpty
                                        ? 'Search any topic to browse royalty-free HD stock videos.'
                                        : _infoText),
                                style: const TextStyle(
                                    fontSize: 12.5, color: Colors.white60),
                              ),
                            )
                          : GridView.builder(
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: 1.18,
                              ),
                              itemCount: _results.length,
                              itemBuilder: (_, idx) => _buildVideoTile(
                                _results[idx],
                                onAfterAdd: () {
                                  if (ctx.mounted) Navigator.pop(ctx);
                                },
                              ),
                            ),
                    ),
                    if (_results.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(_infoText,
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.white60)),
                          const Spacer(),
                          OutlinedButton.icon(
                            onPressed: _isSearching
                                ? null
                                : () => dlgSearch(more: true),
                            icon: const Icon(Icons.add_circle_outline_rounded,
                                size: 14),
                            label: const Text('Load More Videos'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildSourceFilterBar({VoidCallback? onChanged}) {
    final th = StudioTheme.current;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final s in StockVideoService.sources)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () {
                  setState(() => _selectedSource = s.id);
                  onChanged?.call();
                },
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: _selectedSource == s.id
                        ? const Color(0xFF06B6D4).withAlpha(42)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedSource == s.id
                          ? const Color(0xFF22D3EE)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        s.label,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: _selectedSource == s.id
                              ? FontWeight.bold
                              : FontWeight.w500,
                          color: _selectedSource == s.id
                              ? const Color(0xFF67E8F9)
                              : Colors.white70,
                        ),
                      ),
                      if (s.needsKey &&
                          ((s.id == 'pexels' && StockVideoKeys.pexelsKey.isEmpty) ||
                              (s.id == 'pixabay' &&
                                  StockVideoKeys.pixabayKey.isEmpty) ||
                              (s.id == 'coverr' &&
                                  StockVideoKeys.coverrKey.isEmpty))) ...[
                        const SizedBox(width: 3),
                        const Icon(Icons.key_rounded,
                            size: 9.5, color: Colors.amberAccent),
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

  Widget _buildVideoTile(StockVideoItem item, {VoidCallback? onAfterAdd}) {
    final th = StudioTheme.current;
    final busyThis = _isDownloading && _downloadingId == item.id;
    return Container(
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: th.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (item.thumbUrl.isNotEmpty)
                  Image.network(
                    item.thumbUrl,
                    headers: StockVideoService.thumbHeaders,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      color: const Color(0xFF0F172A),
                      alignment: Alignment.center,
                      child: const Icon(Icons.movie_rounded,
                          size: 26, color: Colors.white30),
                    ),
                  )
                else
                  Container(
                    color: const Color(0xFF0F172A),
                    alignment: Alignment.center,
                    child: const Icon(Icons.movie_rounded,
                        size: 26, color: Colors.white30),
                  ),
                Positioned(
                  left: 4,
                  top: 4,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(190),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      item.source,
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: Colors.black.withAlpha(190),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      '${item.resolutionLabel} • ${item.durationLabel}',
                      style: const TextStyle(
                        fontSize: 9.0,
                        fontFamily: 'Consolas',
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                if (busyThis)
                  Container(
                    color: Colors.black.withAlpha(170),
                    alignment: Alignment.center,
                    child: const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.0,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: (widget.isProcessing || _isDownloading)
                            ? null
                            : () async {
                                await _downloadAndAdd(item, asOverlayV2: false);
                                onAfterAdd?.call();
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 3.5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFF06B6D4).withAlpha(42),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: const Color(0xFF06B6D4).withAlpha(140),
                            ),
                          ),
                          child: const Text(
                            '+ Timeline',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF67E8F9),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: InkWell(
                        onTap: (widget.isProcessing || _isDownloading)
                            ? null
                            : () async {
                                await _downloadAndAdd(item, asOverlayV2: true);
                                onAfterAdd?.call();
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 3.5),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFFA855F7).withAlpha(38),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: const Color(0xFFA855F7).withAlpha(140),
                            ),
                          ),
                          child: const Text(
                            '+ V2 B-Roll',
                            style: TextStyle(
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFFE9D5FF),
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
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final activeKeyCount = [
      StockVideoKeys.pexelsKey,
      StockVideoKeys.pixabayKey,
      StockVideoKeys.coverrKey,
    ].where((k) => k.isNotEmpty).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Search Bar + Expand + Keys
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                style: const TextStyle(fontSize: 11.5),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search stock videos (nature, tech, city...)',
                  prefixIcon: const Icon(Icons.search_rounded, size: 14),
                  prefixIconConstraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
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
                onSubmitted: (_) => _runSearch(),
              ),
            ),
            const SizedBox(width: 4),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: Size.zero,
              ),
              onPressed: _isSearching ? null : () => _runSearch(),
              child: _isSearching
                  ? const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.black,
                      ),
                    )
                  : const Text(
                      'Search',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Source Sites Strip
        _buildSourceFilterBar(
          onChanged: () {
            if (_lastQuery.isNotEmpty) _runSearch();
          },
        ),
        const SizedBox(height: 6),

        // Orientation + Quality + API Keys + Full Browser Row
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _orientation,
                isDense: true,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                dropdownColor: th.bgPanel,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                ),
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('Any Ratio')),
                  DropdownMenuItem(value: 'landscape', child: Text('16:9 Wide')),
                  DropdownMenuItem(value: 'portrait', child: Text('9:16 Reels')),
                ],
                onChanged: (v) {
                  setState(() => _orientation = v ?? 'all');
                  if (_lastQuery.isNotEmpty) _runSearch();
                },
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _quality,
                isDense: true,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                dropdownColor: th.bgPanel,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                ),
                items: const [
                  DropdownMenuItem(value: 'hd', child: Text('HD 1080p')),
                  DropdownMenuItem(value: 'sd', child: Text('Fast 720p')),
                ],
                onChanged: (v) => setState(() => _quality = v ?? 'hd'),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'Add Free Pexels / Pixabay / Coverr API Keys ($activeKeyCount/3 linked)',
              child: InkWell(
                onTap: _openApiKeysDialog,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: activeKeyCount > 0
                        ? const Color(0xFF22C55E).withAlpha(28)
                        : th.bgInput,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: activeKeyCount > 0
                          ? const Color(0xFF22C55E).withAlpha(110)
                          : th.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.vpn_key_rounded,
                          size: 12,
                          color: activeKeyCount > 0
                              ? const Color(0xFF4ADE80)
                              : Colors.amberAccent),
                      const SizedBox(width: 3),
                      Text(
                        'Keys',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: activeKeyCount > 0
                              ? const Color(0xFF4ADE80)
                              : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Tooltip(
              message: 'Open Full-Screen Stock Video Browser',
              child: InkWell(
                onTap: _openFullScreenBrowser,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  height: 28,
                  width: 28,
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

        // Quick Trending Search Chips
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final chip in _quickChips)
              InkWell(
                onTap: _isSearching ? null : () => _runSearch(overrideQuery: chip),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: th.bgInput,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: th.border),
                  ),
                  child: Text(
                    chip,
                    style: const TextStyle(fontSize: 10, color: Colors.white70),
                  ),
                ),
              ),
          ],
        ),

        if (_infoText.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            _infoText,
            style: const TextStyle(fontSize: 10.5, color: Colors.white60),
          ),
        ],

        if (_results.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 295,
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 1.02,
              ),
              itemCount: _results.length,
              itemBuilder: (_, idx) => _buildVideoTile(_results[idx]),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed:
                      _isSearching ? null : () => _runSearch(loadMore: true),
                  icon: const Icon(Icons.expand_more_rounded, size: 14),
                  label: const Text('Load More', style: TextStyle(fontSize: 10.5)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _openFullScreenBrowser,
                  icon: const Icon(Icons.grid_view_rounded, size: 13),
                  label: const Text('Full View', style: TextStyle(fontSize: 10.5)),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
