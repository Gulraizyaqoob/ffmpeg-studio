part of 'home_screen.dart';

/// Modular Resources Bin Panel (extracted from home_screen.dart)
/// Edit ONLY this file whenever updating the Resources Window, Auto-Folders, or Proxy actions.
extension _ResourcesBinPanelExt on _HomeScreenState {
  /// 1-Click 720p Proxy generator for smooth editing of heavy 4K videos on Core i5 laptops
  Future<void> _handleCreateProxy720p(_MediaPoolItem item) async {
    if (_isAnyBusy || item.kind != 'video' || !File(item.path).existsSync()) return;
    setState(() {
      _isProcessing = true;
      _showStatusCard = true;
      _progress = 0.20;
      _statusMessage = 'Creating 720p Proxy for ${item.displayName}...';
    });
    _syncSpinner();
    try {
      final proxyPath = await ProjectRecoveryService.createProxy720p(item.path);
      if (!mounted) return;
      _addFileToMediaPool(proxyPath, silent: true);
      setState(() {
        _progress = 1.0;
        _statusMessage = '720p Proxy Ready: ${p.basename(proxyPath)} (Smooth editing enabled!)';
        _showStatusCard = true;
      });
    } catch (e) {
      if (mounted) _setStatus('Proxy Error: $e');
    } finally {
      if (mounted) {
        setState(() => _isProcessing = false);
        _syncSpinner();
      }
    }
  }

  /// Spacious Premiere Pro / CapCut-Inspired Project Resources Panel:
  /// - Smart Auto-Folders (`Videos`, `Auto B-Rolls`, `Motion Graphics`, `Audio & SFX`, `Images & SRT`)
  /// - Folders / Flat Toggle + 1-Click Expand (`⤢`) Full-Width Mode
  /// - Clean Display Names + Used Green Dot + Hover-Only Actions
  /// - Auto-Restores all files into folders when reloading `.ffproj` projects!
  Widget _buildProjectResourcesPanel({
    bool isExpandedMode = false,
    double? availableWidth,
  }) {
    final usedPaths = _collectTimelineUsedPaths();
    final q = _resourceSearchQuery.trim().toLowerCase();
    final isFiltering = q.isNotEmpty || _resourceKindFilter != 'all';

    // When searching or filtering by type from ALL, search across ALL folders immediately
    final showRootFolders =
        _activeBinFilter == 'ALL' && _resourceFolderView && !isFiltering;

    var visibleItems = _activeBinFilter == 'ALL'
        ? List<_MediaPoolItem>.from(_mediaPool)
        : _mediaPool
            .where((m) =>
                m.binName == _activeBinFilter ||
                m.binName.startsWith('$_activeBinFilter/'))
            .toList();

    if (_resourceKindFilter != 'all') {
      visibleItems = visibleItems.where((m) {
        if (_resourceKindFilter == 'video') {
          return m.kind == 'video' || m.kind == 'black_video';
        }
        return m.kind == _resourceKindFilter;
      }).toList();
    }

    if (q.isNotEmpty) {
      visibleItems = visibleItems.where((m) {
        return m.name.toLowerCase().contains(q) ||
            m.displayName.toLowerCase().contains(q) ||
            m.kind.toLowerCase().contains(q) ||
            m.resolution.toLowerCase().contains(q) ||
            m.binName.toLowerCase().contains(q) ||
            m.extraInfo.toLowerCase().contains(q);
      }).toList();
    }

    visibleItems.sort((a, b) {
      int cmp;
      switch (_resourceSortBy) {
        case 'duration':
          cmp = (a.durationSec ?? -1.0).compareTo(b.durationSec ?? -1.0);
          break;
        case 'size':
          cmp = a.fileSizeBytes.compareTo(b.fileSizeBytes);
          break;
        case 'kind':
          cmp = a.kind.compareTo(b.kind);
          if (cmp == 0) {
            cmp = a.displayName
                .toLowerCase()
                .compareTo(b.displayName.toLowerCase());
          }
          break;
        case 'name':
        default:
          cmp = a.displayName
              .toLowerCase()
              .compareTo(b.displayName.toLowerCase());
          break;
      }
      return _resourceSortAsc ? cmp : -cmp;
    });

    // Root Smart Auto-Folders (only non-empty auto-folders + any user-created custom bins!)
    final List<String> directSubBins;
    final List<_MediaPoolItem> itemsToShow;
    if (showRootFolders) {
      final rootTopBins = <String>[];
      for (final b in _bins) {
        if (b.contains('/')) continue;
        final isAuto = _HomeScreenState._autoFolderOrder.contains(b);
        final hasItems = _mediaPool
            .any((m) => m.binName == b || m.binName.startsWith('$b/'));
        if (hasItems || !isAuto) {
          rootTopBins.add(b);
        }
      }
      directSubBins = rootTopBins;
      itemsToShow = <_MediaPoolItem>[];
    } else if (_activeBinFilter == 'ALL') {
      directSubBins = <String>[];
      itemsToShow = visibleItems;
    } else {
      directSubBins = _bins.where((b) {
        if (!b.startsWith('$_activeBinFilter/')) return false;
        final rest = b.substring(_activeBinFilter.length + 1);
        if (rest.contains('/')) return false;
        if (q.isNotEmpty && !rest.toLowerCase().contains(q)) return false;
        return true;
      }).toList();
      itemsToShow = visibleItems
          .where((m) => m.binName == _activeBinFilter || isFiltering)
          .toList();
    }

    _MediaPoolItem? selectedResItem;
    if (_selectedResourceId != null) {
      for (final m in _mediaPool) {
        if (m.id == _selectedResourceId) {
          selectedResItem = m;
          break;
        }
      }
    }

    final selectedPoolItems = itemsToShow
        .where((m) => _selectedResourceIds.contains(m.id))
        .toList();
    final selectedDraggablePaths = selectedPoolItems
        .where((m) => m.kind != 'sequence')
        .map((m) => m.path)
        .toList();

    final effectivePanelW = isExpandedMode
        ? (availableWidth ?? 960.0)
        : _resourcesPanelWidth;
    final listTableWidth = math.max(effectivePanelW - 10.0, 290.0);

    final countLabel = isFiltering
        ? '${visibleItems.length}/${_mediaPool.length}'
        : showRootFolders
            ? '${directSubBins.length} ${directSubBins.length == 1 ? "folder" : "folders"} • ${_mediaPool.length}'
            : '${itemsToShow.length}';

    final th = StudioTheme.current;
    const kindLabels = {
      'all': 'All',
      'video': 'Video',
      'audio': 'Audio',
      'image': 'Image',
      'srt': 'SRT',
      'sequence': 'Seq',
    };

    return Container(
      width: isExpandedMode ? null : _resourcesPanelWidth,
      margin: isExpandedMode
          ? const EdgeInsets.fromLTRB(10, 8, 10, 2)
          : const EdgeInsets.fromLTRB(10, 8, 0, 2),
      decoration: BoxDecoration(
        color: th.bgPanel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isExpandedMode ? th.accent.withAlpha(150) : th.border,
          width: isExpandedMode ? 1.3 : 1.0,
        ),
      ),
      child: Column(
        children: [
          // 1. ULTRA-SLIM SPACIOUS HEADER (29px): Title + Count + Folders/Flat + Bins + Import + Expand
          Container(
            height: 29,
            padding: const EdgeInsets.symmetric(horizontal: 7),
            decoration: BoxDecoration(
              color: th.bgHeader,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(10)),
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                const Icon(Icons.perm_media_rounded,
                    size: 13, color: Color(0xFF06B6D4)),
                const SizedBox(width: 4),
                const Text(
                  'Resources',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 5),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: _selectedResourceIds.length > 1
                        ? const Color(0xFF06B6D4).withAlpha(35)
                        : Colors.white.withAlpha(10),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _selectedResourceIds.length > 1
                        ? '${_selectedResourceIds.length} sel'
                        : countLabel,
                    style: TextStyle(
                      fontSize: 11.0,
                      fontFamily: 'Consolas',
                      fontWeight: FontWeight.w600,
                      color: _selectedResourceIds.length > 1
                          ? const Color(0xFF22D3EE)
                          : Colors.white60,
                    ),
                  ),
                ),
                const Spacer(),
                // Folders / Flat Quick Switch
                Tooltip(
                  message: _resourceFolderView
                      ? 'Showing Auto-Folders — Click for Flat All-Files View'
                      : 'Showing Flat List — Click for Auto-Folders View',
                  child: InkWell(
                    onTap: () => setState(() {
                      _resourceFolderView = !_resourceFolderView;
                      if (_resourceFolderView) _activeBinFilter = 'ALL';
                    }),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 20,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: _resourceFolderView
                            ? Colors.amberAccent.withAlpha(24)
                            : th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _resourceFolderView
                              ? Colors.amberAccent.withAlpha(110)
                              : th.border,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _resourceFolderView
                                ? Icons.folder_rounded
                                : Icons.format_list_bulleted_rounded,
                            size: 10.5,
                            color: _resourceFolderView
                                ? Colors.amberAccent
                                : th.textMuted,
                          ),
                          const SizedBox(width: 2.5),
                          Text(
                            _resourceFolderView ? 'Folders' : 'Flat',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.w600,
                              color: _resourceFolderView
                                  ? Colors.amberAccent
                                  : th.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                if (itemsToShow.isNotEmpty)
                  Tooltip(
                    message: _selectedResourceIds.length == itemsToShow.length
                        ? 'Clear Selection'
                        : 'Select All (${itemsToShow.length})',
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          if (_selectedResourceIds.length ==
                              itemsToShow.length) {
                            _selectedResourceIds.clear();
                            _selectedResourceId = null;
                          } else {
                            _selectedResourceIds
                              ..clear()
                              ..addAll(itemsToShow.map((m) => m.id));
                            _selectedResourceId = itemsToShow.first.id;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.all(2.5),
                        child: Icon(
                          _selectedResourceIds.length == itemsToShow.length
                              ? Icons.deselect_rounded
                              : Icons.select_all_rounded,
                          size: 13,
                          color: _selectedResourceIds.length > 1
                              ? const Color(0xFF22D3EE)
                              : Colors.white54,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(width: 3),
                // Compact Bin Manager Menu
                PopupMenuButton<String>(
                  tooltip: 'Jump to Folder or Create / Manage Bins',
                  color: th.bgPanel,
                  onSelected: (val) {
                    if (val == '__new_bin__') {
                      _showCreateBinDialog(defaultParent: '');
                    } else if (val == '__new_sub__') {
                      _showCreateBinDialog(defaultParent: _activeBinFilter);
                    } else if (val == '__del_bin__') {
                      _deleteBin(_activeBinFilter);
                    } else {
                      setState(() => _activeBinFilter = val);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'ALL',
                      child: Row(children: [
                        Icon(
                          Icons.folder_copy_rounded,
                          size: 14,
                          color: _activeBinFilter == 'ALL'
                              ? const Color(0xFF22D3EE)
                              : Colors.white60,
                        ),
                        const SizedBox(width: 8),
                        Text('All Folders (${_mediaPool.length})',
                            style: const TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    for (final b in _bins)
                      () {
                        final cnt = _mediaPool
                            .where((m) =>
                                m.binName == b || m.binName.startsWith('$b/'))
                            .length;
                        final fv = _folderVisuals(b);
                        return PopupMenuItem(
                          value: b,
                          child: Row(children: [
                            Icon(
                              fv.icon,
                              size: 14,
                              color: _activeBinFilter == b
                                  ? fv.accent
                                  : fv.accent.withAlpha(180),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${b.contains('/') ? '↳ ' : ''}${b.split('/').last} ($cnt)',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                          ]),
                        );
                      }(),
                    const PopupMenuDivider(),
                    const PopupMenuItem(
                      value: '__new_bin__',
                      child: Row(children: [
                        Icon(Icons.create_new_folder_rounded,
                            size: 14, color: Color(0xFF22D3EE)),
                        SizedBox(width: 8),
                        Text('+ New Folder / Bin',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    if (_activeBinFilter != 'ALL')
                      PopupMenuItem(
                        value: '__new_sub__',
                        child: Row(children: [
                          const Icon(Icons.subdirectory_arrow_right_rounded,
                              size: 14, color: Color(0xFF22D3EE)),
                          const SizedBox(width: 8),
                          Text(
                            '+ Sub-Folder in "${_activeBinFilter.split('/').last}"',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                        ]),
                      ),
                    if (_activeBinFilter != 'ALL' &&
                        !_HomeScreenState._autoFolderOrder.contains(_activeBinFilter))
                      PopupMenuItem(
                        value: '__del_bin__',
                        child: Row(children: [
                          const Icon(Icons.delete_outline_rounded,
                              size: 14, color: Colors.redAccent),
                          const SizedBox(width: 8),
                          Text(
                            'Delete "${_activeBinFilter.split('/').last}"',
                            style: const TextStyle(
                                fontSize: 11.5, color: Colors.redAccent),
                          ),
                        ]),
                      ),
                  ],
                  child: Container(
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 4.5),
                    decoration: BoxDecoration(
                      color: th.bgSurface,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: th.border),
                    ),
                    child: const Icon(Icons.create_new_folder_outlined,
                        size: 12, color: Colors.white70),
                  ),
                ),
                const SizedBox(width: 4),
                // Unified + Import Menu
                PopupMenuButton<String>(
                  enabled: !_isProcessing,
                  tooltip:
                      'Import Media (Video, Audio, Image, SRT) or New Sequence',
                  color: th.bgPanel,
                  onSelected: (val) {
                    switch (val) {
                      case 'any':
                        _importAnyResource();
                        break;
                      case 'video':
                      case 'audio':
                      case 'image':
                      case 'srt':
                        _importSpecificMedia(val);
                        break;
                      case 'seq':
                        _showNewSequenceDialog();
                        break;
                      case 'black':
                        _showCreateBlackVideoDialog();
                        break;
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'any',
                      child: Row(children: [
                        Icon(Icons.add_to_photos_rounded,
                            size: 15, color: Color(0xFF22D3EE)),
                        SizedBox(width: 8),
                        Text('Import Any Media (Multi-Select)',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ]),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'video',
                      child: Row(children: [
                        Icon(Icons.videocam_rounded,
                            size: 14, color: Color(0xFF06B6D4)),
                        SizedBox(width: 8),
                        Text('Import Video', style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'audio',
                      child: Row(children: [
                        Icon(Icons.audiotrack_rounded,
                            size: 14, color: Colors.greenAccent),
                        SizedBox(width: 8),
                        Text('Import Audio / Music',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'image',
                      child: Row(children: [
                        Icon(Icons.image_rounded,
                            size: 14, color: Color(0xFFA855F7)),
                        SizedBox(width: 8),
                        Text('Import Image / Logo',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'srt',
                      child: Row(children: [
                        Icon(Icons.closed_caption_rounded,
                            size: 14, color: Color(0xFFFACC15)),
                        SizedBox(width: 8),
                        Text('Import .SRT Subtitles',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'seq',
                      child: Row(children: [
                        Icon(Icons.video_settings_rounded,
                            size: 14, color: Color(0xFF38BDF8)),
                        SizedBox(width: 8),
                        Text('New Sequence...',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                    PopupMenuItem(
                      value: 'black',
                      child: Row(children: [
                        Icon(Icons.crop_din_rounded,
                            size: 14, color: Colors.white70),
                        SizedBox(width: 8),
                        Text('New Black Video / Matte...',
                            style: TextStyle(fontSize: 11.5)),
                      ]),
                    ),
                  ],
                  child: Container(
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 5.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF06B6D4).withAlpha(42),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                          color: const Color(0xFF06B6D4).withAlpha(140)),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.add_rounded,
                            size: 12, color: Color(0xFF67E8F9)),
                        SizedBox(width: 1.5),
                        Text(
                          'Import',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // 1-Click Expand / Collapse Resources Panel (Full Top Width!)
                Tooltip(
                  message: isExpandedMode
                      ? 'Restore Normal Side Panel'
                      : 'Expand Resources Full Width (Spacious View)',
                  child: InkWell(
                    onTap: () => setState(
                        () => _resourcesExpanded = !_resourcesExpanded),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      height: 20,
                      width: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: isExpandedMode
                            ? const Color(0xFF06B6D4).withAlpha(55)
                            : th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: isExpandedMode
                              ? const Color(0xFF06B6D4)
                              : th.border,
                        ),
                      ),
                      child: Icon(
                        isExpandedMode
                            ? Icons.close_fullscreen_rounded
                            : Icons.open_in_full_rounded,
                        size: 11.5,
                        color: isExpandedMode
                            ? const Color(0xFF67E8F9)
                            : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. SLIM SEARCH + TYPE FILTER BAR (24px compact row)
          Container(
            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
            decoration: BoxDecoration(
              color: th.bgPanel,
              border: Border(bottom: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 23,
                    child: TextField(
                      controller: _resourceSearchController,
                      style:
                          const TextStyle(fontSize: 11.0, color: Colors.white),
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: th.bgInput,
                        hintText: 'Search media or B-Roll...',
                        hintStyle: const TextStyle(
                            fontSize: 11.0, color: Colors.white38),
                        prefixIcon: const Icon(Icons.search_rounded,
                            size: 13, color: Colors.white54),
                        prefixIconConstraints:
                            const BoxConstraints(minWidth: 22, minHeight: 22),
                        suffixIcon: _resourceSearchQuery.isNotEmpty
                            ? InkWell(
                                onTap: () {
                                  _resourceSearchController.clear();
                                  setState(() => _resourceSearchQuery = '');
                                },
                                child: const Icon(Icons.close_rounded,
                                    size: 12.5, color: Colors.white54),
                              )
                            : null,
                        suffixIconConstraints:
                            const BoxConstraints(minWidth: 20, minHeight: 22),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 3),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide:
                              BorderSide(color: Colors.white.withAlpha(20)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide:
                              BorderSide(color: Colors.white.withAlpha(20)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(5),
                          borderSide: const BorderSide(
                              color: Color(0xFF06B6D4), width: 1.1),
                        ),
                      ),
                      onChanged: (v) =>
                          setState(() => _resourceSearchQuery = v),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                PopupMenuButton<String>(
                  tooltip: 'Filter Media by Type',
                  color: th.bgPanel,
                  onSelected: (v) => setState(() => _resourceKindFilter = v),
                  itemBuilder: (_) => [
                    for (final entry in kindLabels.entries)
                      PopupMenuItem(
                        value: entry.key,
                        child: Text(
                          '${entry.value}${_resourceKindFilter == entry.key ? " ✓" : ""}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                      ),
                  ],
                  child: Container(
                    height: 23,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: _resourceKindFilter != 'all'
                          ? const Color(0xFF06B6D4).withAlpha(32)
                          : th.bgInput,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: _resourceKindFilter != 'all'
                            ? const Color(0xFF06B6D4)
                            : Colors.white.withAlpha(20),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.filter_list_rounded,
                          size: 11.5,
                          color: _resourceKindFilter != 'all'
                              ? const Color(0xFF22D3EE)
                              : Colors.white60,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          kindLabels[_resourceKindFilter] ?? 'All',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.w600,
                            color: _resourceKindFilter != 'all'
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. ONE-CLICK BACK + BREADCRUMB BAR (Only when inside a Folder!)
          if (_activeBinFilter != 'ALL')
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
              decoration: BoxDecoration(
                color: th.bgHeader,
                border: Border(bottom: BorderSide(color: th.border)),
              ),
              child: Row(
                children: [
                  InkWell(
                    onTap: () {
                      final slashIdx = _activeBinFilter.lastIndexOf('/');
                      setState(() {
                        _activeBinFilter = slashIdx == -1
                            ? 'ALL'
                            : _activeBinFilter.substring(0, slashIdx);
                      });
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 1.5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withAlpha(28),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                            color: const Color(0xFF06B6D4).withAlpha(90)),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.arrow_back_rounded,
                              size: 10.5, color: Color(0xFF67E8F9)),
                          SizedBox(width: 2.5),
                          Text(
                            'Back',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF67E8F9),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          InkWell(
                            onTap: () =>
                                setState(() => _activeBinFilter = 'ALL'),
                            child: const Text(
                              'Folders',
                              style: TextStyle(
                                fontSize: 11.0,
                                color: Color(0xFF06B6D4),
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                          ...() {
                            final parts = _activeBinFilter.split('/');
                            final widgets = <Widget>[];
                            String acc = '';
                            for (int i = 0; i < parts.length; i++) {
                              acc = i == 0 ? parts[i] : '$acc/${parts[i]}';
                              final target = acc;
                              final isLast = i == parts.length - 1;
                              final fv = _folderVisuals(target);
                              widgets.add(const Text(' / ',
                                  style: TextStyle(
                                      fontSize: 11.0, color: Colors.white38)));
                              widgets.add(InkWell(
                                onTap: isLast
                                    ? null
                                    : () => setState(
                                        () => _activeBinFilter = target),
                                child: Text(
                                  parts[i],
                                  style: TextStyle(
                                    fontSize: 11.0,
                                    fontWeight: isLast
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isLast
                                        ? fv.accent
                                        : const Color(0xFF06B6D4),
                                  ),
                                ),
                              ));
                            }
                            return widgets;
                          }(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // 4. MAIN MEDIA AREA: SMART AUTO-FOLDERS / LIST VIEW / GRID VIEW
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onDoubleTap: _isProcessing ? null : _importAnyResource,
              child: (itemsToShow.isEmpty && directSubBins.isEmpty)
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: StudioTheme.current.accent.withAlpha(20),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: StudioTheme.current.accent.withAlpha(90),
                                ),
                              ),
                              child: Icon(
                                isFiltering
                                    ? Icons.search_off_rounded
                                    : Icons.video_call_rounded,
                                size: 26,
                                color: StudioTheme.current.accentSoft,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isFiltering
                                  ? 'No matching media found'
                                  : 'Drop Video or Media Here',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: StudioTheme.current.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              isFiltering
                                  ? 'Clear search or switch the filter above'
                                  : 'Or double-click anywhere here to import files',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: StudioTheme.current.textMuted,
                              ),
                            ),
                            if (!isFiltering) ...[
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: StudioTheme.current.bgSurface,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: StudioTheme.current.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (final step in const [
                                      ('1', 'Import or drop Video, Audio, Images or SRT'),
                                      ('2', 'Trim, add Captions, Transitions & Color Grade'),
                                      ('3', 'Export 16:9 YouTube or 9:16 Reels / Shorts'),
                                    ])
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 3),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 18,
                                              height: 18,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: StudioTheme.current.accent.withAlpha(32),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                step.$1,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold,
                                                  color: StudioTheme.current.accentSoft,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                step.$2,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: StudioTheme.current.textPrimary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  : _resourceViewMode == 'grid'
                      ? _buildResourcesGridView(
                          directSubBins,
                          itemsToShow,
                          usedPaths: usedPaths,
                          panelWidth: effectivePanelW,
                        )
                      : _buildResourcesListView(
                          directSubBins,
                          itemsToShow,
                          listTableWidth,
                          usedPaths: usedPaths,
                          showFolderColumn:
                              _activeBinFilter == 'ALL' && !showRootFolders,
                        ),
            ),
          ),

          // 5. SELECTED CLIP(S) DETAILS / MULTI-SELECT ACTION STRIP
          if (selectedPoolItems.length > 1)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
              decoration: BoxDecoration(
                color: const Color(0xFF06B6D4).withAlpha(24),
                border: Border(
                  top: BorderSide(color: const Color(0xFF06B6D4).withAlpha(110)),
                ),
              ),
              child: Row(
                children: [
                  const Icon(Icons.layers_rounded,
                      size: 11.5, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '${selectedPoolItems.length} selected (Drag to Timeline)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                  ),
                  if (selectedDraggablePaths.isNotEmpty)
                    InkWell(
                      onTap: _isProcessing
                          ? null
                          : () => _addMultipleMediaToTimeline(
                              selectedDraggablePaths),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '+ Add ${selectedDraggablePaths.length}',
                          style: const TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.bold,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(width: 4),
                  InkWell(
                    onTap: () => setState(() {
                      _selectedResourceIds.clear();
                      _selectedResourceId = null;
                    }),
                    child: const Icon(Icons.close_rounded,
                        size: 12.5, color: Colors.white60),
                  ),
                ],
              ),
            )
          else if (selectedResItem != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
              decoration: BoxDecoration(
                color: StudioTheme.current.bgInput,
                border: Border(
                  top: BorderSide(color: const Color(0xFF06B6D4).withAlpha(65)),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: usedPaths.contains(selectedResItem.path)
                          ? const Color(0xFF4ADE80)
                          : _mediaItemVisuals(selectedResItem.kind).labelBox,
                      shape: usedPaths.contains(selectedResItem.path)
                          ? BoxShape.circle
                          : BoxShape.rectangle,
                      borderRadius: usedPaths.contains(selectedResItem.path)
                          ? null
                          : BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      '${selectedResItem.displayName}  •  ${selectedResItem.formattedDuration}  •  ${selectedResItem.specsSummary}'
                      '${selectedResItem.fileSizeBytes > 0 ? "  •  ${selectedResItem.formattedSize}" : ""}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.0,
                        fontFamily: 'Consolas',
                        color: Colors.white70,
                      ),
                    ),
                  ),
                ],
              ),
            ),

          // 6. COMPACT SINGLE-ROW BOTTOM TOOLBAR (List/Grid + Zoom + Seq + Black + Delete)
          Container(
            height: 27,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: th.bgHeader,
              borderRadius:
                  const BorderRadius.vertical(bottom: Radius.circular(10)),
              border: Border(top: BorderSide(color: th.border)),
            ),
            child: Row(
              children: [
                Tooltip(
                  message: 'List View',
                  child: InkWell(
                    onTap: () => setState(() => _resourceViewMode = 'list'),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: _resourceViewMode == 'list'
                            ? const Color(0xFF06B6D4).withAlpha(45)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _resourceViewMode == 'list'
                              ? const Color(0xFF06B6D4)
                              : Colors.white12,
                        ),
                      ),
                      child: Icon(
                        Icons.view_list_rounded,
                        size: 12,
                        color: _resourceViewMode == 'list'
                            ? const Color(0xFF06B6D4)
                            : Colors.white54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3.5),
                Tooltip(
                  message: 'Grid / Visual Card View',
                  child: InkWell(
                    onTap: () => setState(() => _resourceViewMode = 'grid'),
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.all(2.5),
                      decoration: BoxDecoration(
                        color: _resourceViewMode == 'grid'
                            ? const Color(0xFF06B6D4).withAlpha(45)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: _resourceViewMode == 'grid'
                              ? const Color(0xFF06B6D4)
                              : Colors.white12,
                        ),
                      ),
                      child: Icon(
                        Icons.grid_view_rounded,
                        size: 12,
                        color: _resourceViewMode == 'grid'
                            ? const Color(0xFF06B6D4)
                            : Colors.white54,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: SliderTheme(
                    data: const SliderThemeData(
                      trackHeight: 2.0,
                      thumbShape:
                          RoundSliderThumbShape(enabledThumbRadius: 3.8),
                      overlayShape:
                          RoundSliderOverlayShape(overlayRadius: 6.5),
                    ),
                    child: Slider(
                      value: _resourceZoom,
                      min: 0.0,
                      max: 1.0,
                      activeColor: const Color(0xFF06B6D4),
                      inactiveColor: Colors.white12,
                      onChanged: (v) => setState(() => _resourceZoom = v),
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Tooltip(
                  message: 'New Sequence (Ratio, Resolution & FPS)',
                  child: InkWell(
                    onTap: _isProcessing ? null : _showNewSequenceDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4.5, vertical: 2),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: th.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.video_settings_rounded,
                              size: 10.5, color: th.accentSoft),
                          const SizedBox(width: 2),
                          Text('Seq',
                              style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.w600,
                                  color: th.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3.5),
                Tooltip(
                  message: 'New Stretchable Black Video / Matte',
                  child: InkWell(
                    onTap: _isProcessing ? null : _showCreateBlackVideoDialog,
                    borderRadius: BorderRadius.circular(4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 4.5, vertical: 2),
                      decoration: BoxDecoration(
                        color: th.bgSurface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: th.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.crop_din_rounded,
                              size: 10.5, color: th.textMuted),
                          const SizedBox(width: 2),
                          Text('Black',
                              style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.w600,
                                  color: th.textPrimary)),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 3.5),
                Tooltip(
                  message: _selectedResourceIds.length > 1
                      ? 'Remove ${_selectedResourceIds.length} selected items from Resources'
                      : (selectedResItem != null
                          ? 'Remove "${selectedResItem.displayName}" from Resources'
                          : 'Select item(s) to remove'),
                  child: InkWell(
                    onTap: (_isProcessing ||
                            (selectedResItem == null &&
                                _selectedResourceIds.isEmpty))
                        ? null
                        : () {
                            final toRemove =
                                Set<String>.from(_selectedResourceIds);
                            if (selectedResItem != null) {
                              toRemove.add(selectedResItem.id);
                            }
                            setState(() {
                              _mediaPool.removeWhere(
                                  (m) => toRemove.contains(m.id));
                              _selectedResourceIds.clear();
                              _selectedResourceId = null;
                            });
                          },
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(2.5),
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 13,
                        color: (selectedResItem != null ||
                                _selectedResourceIds.isNotEmpty)
                            ? Colors.redAccent
                            : Colors.white24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Spacious Sortable List View (Hover-Only Actions give ~100px more space to Clean File Names!)
  Widget _buildResourcesListView(
    List<String> directSubBins,
    List<_MediaPoolItem> visibleItems,
    double tableWidth, {
    required Set<String> usedPaths,
    bool showFolderColumn = false,
  }) {
    final rowPadV = 3.5 + (_resourceZoom * 4.5);
    final showColumnHeader = visibleItems.isNotEmpty;

    return Scrollbar(
      controller: _resourceVerticalScrollCtrl,
      thumbVisibility: true,
      thickness: 5,
      radius: const Radius.circular(4),
      child: Column(
        children: [
          if (showColumnHeader)
            Container(
              height: 22,
              decoration: BoxDecoration(
                color: StudioTheme.current.bgInput,
                border: Border(
                  bottom: BorderSide(color: Colors.white.withAlpha(20)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: _resourceSortHeaderCell('Name', 'name', width: 120),
                  ),
                  if (showFolderColumn && tableWidth >= 460)
                    const SizedBox(
                      width: 88,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 4),
                        child: Text(
                          'Folder',
                          style: TextStyle(
                            fontSize: 11.0,
                            fontWeight: FontWeight.w600,
                            color: Colors.white54,
                          ),
                        ),
                      ),
                    ),
                  _resourceSortHeaderCell('Dur', 'duration', width: 46),
                  if (tableWidth >= 430)
                    _resourceSortHeaderCell('Specs', 'kind', width: 92),
                  if (tableWidth >= 540)
                    _resourceSortHeaderCell('Size', 'size', width: 54),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              controller: _resourceVerticalScrollCtrl,
              padding: const EdgeInsets.only(bottom: 12),
              children: [
                for (final sb in directSubBins)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(6, 5, 6, 0),
                    child: _subBinFolderTile(sb, usedPaths: usedPaths),
                  ),
                for (int i = 0; i < visibleItems.length; i++)
                  _draggableMediaRow(
                    visibleItems[i],
                    i,
                    rowPadV,
                    visibleItems,
                    tableWidth: tableWidth,
                    usedPaths: usedPaths,
                    showFolderColumn: showFolderColumn,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Spacious Visual Grid View (Auto-scales up to 5 columns when Expanded!)
  Widget _buildResourcesGridView(
    List<String> directSubBins,
    List<_MediaPoolItem> visibleItems, {
    required Set<String> usedPaths,
    double panelWidth = 360.0,
  }) {
    final targetCardW = 115.0 + (_resourceZoom * 110.0);
    final crossAxisCount =
        (panelWidth / targetCardW).floor().clamp(1, 6);
    final aspect = _resourceZoom > 0.72 ? 1.85 : 1.12;

    return Scrollbar(
      controller: _resourceVerticalScrollCtrl,
      thumbVisibility: true,
      thickness: 5,
      radius: const Radius.circular(4),
      child: CustomScrollView(
        controller: _resourceVerticalScrollCtrl,
        slivers: [
          if (directSubBins.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount:
                      panelWidth >= 700 ? 4 : (panelWidth >= 460 ? 2 : 1),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  mainAxisExtent: 46,
                ),
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _subBinFolderTile(
                    directSubBins[i],
                    usedPaths: usedPaths,
                    compactGridCard: true,
                  ),
                  childCount: directSubBins.length,
                ),
              ),
            ),
          if (visibleItems.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.all(6),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: aspect,
                ),
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _draggableMediaCard(
                    visibleItems[i],
                    visibleItems,
                    usedPaths: usedPaths,
                  ),
                  childCount: visibleItems.length,
                ),
              ),
            ),
        ],
      ),
    );
  }

}
