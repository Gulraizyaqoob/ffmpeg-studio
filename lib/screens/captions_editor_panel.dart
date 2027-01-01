part of 'home_screen.dart';

/// Modular Captions & Text Editor Panel (extracted from home_screen.dart)
/// Edit ONLY this file whenever updating Captions UI, Find & Replace, Timing Shift, or Style Presets.
extension _CaptionsEditorPanelExt on _HomeScreenState {
  Future<void> _handleRefreshGeminiModels() async {
    if (_refreshingGeminiModels) return;
    final typedKey = _geminiKeyController.text.trim();
    if (typedKey.isNotEmpty) {
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }
    // ignore: invalid_use_of_protected_member
    setState(() => _refreshingGeminiModels = true);
    _setStatus('Refreshing Gemini models...');
    try {
      final res = await AiToolsService.refreshGeminiModels();
      if (!mounted) return;
      _setStatus(res.message.replaceAll('\n', ' • '));
      final modelsText = res.models.isEmpty
          ? ''
          : '\n\nRanked models:\n${res.models.take(20).map((m) => '• $m').join('\n')}';
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: StudioTheme.current.bgPanel,
          title: Row(
            children: [
              Icon(
                res.ok
                    ? Icons.check_circle_rounded
                    : Icons.error_outline_rounded,
                size: 18,
                color: res.ok ? Colors.greenAccent : Colors.redAccent,
              ),
              const SizedBox(width: 8),
              Text(
                res.ok ? 'Gemini Models Refreshed' : 'Gemini Model Refresh',
                style: const TextStyle(fontSize: 13.5),
              ),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: SelectableText(
              '${res.message}$modelsText',
              style: const TextStyle(
                fontSize: 11.5,
                fontFamily: 'Consolas',
                color: Colors.white,
              ),
            ),
          ),
          actions: [
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } finally {
      if (mounted) {
        // ignore: invalid_use_of_protected_member
        setState(() => _refreshingGeminiModels = false);
      }
    }
  }

  Widget _buildCaptionFindReplacePanel({
    required String activeTrackId,
    required CaptionTrackStyle editStyle,
    required Color trackAccent,
    required int totalBlocks,
  }) {
    final hasQuery = _capFindController.text.isNotEmpty;
    final List<({String trackId, CaptionItem cap, int count})> matches =
        hasQuery ? _findCaptionMatches() : const [];
    final totalOccurrences = matches.fold<int>(0, (s, m) => s + m.count);
    final dir = editStyle.isRtl ? TextDirection.rtl : TextDirection.ltr;

    Widget optChip({
      required String label,
      required String tooltip,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: _isAnyBusy ? null : onTap,
          borderRadius: BorderRadius.circular(5),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
            decoration: BoxDecoration(
              color: active
                  ? trackAccent.withAlpha(36)
                  : StudioTheme.current.bgInput,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: active ? trackAccent : StudioTheme.current.border,
                width: active ? 1.15 : 0.85,
              ),
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11.0,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                color: active ? Colors.white : Colors.white60,
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            InkWell(
              onTap: () => setState(() {
                _showCaptionFindReplace = !_showCaptionFindReplace;
                if (_showCaptionFindReplace) _showCaptionTimingShift = false;
              }),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                decoration: BoxDecoration(
                  color: _showCaptionFindReplace
                      ? trackAccent.withAlpha(34)
                      : StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _showCaptionFindReplace
                        ? trackAccent
                        : StudioTheme.current.border,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.find_replace_rounded,
                      size: 11.5,
                      color: _showCaptionFindReplace
                          ? trackAccent
                          : Colors.white70,
                    ),
                    const SizedBox(width: 3.5),
                    Text(
                      'Find',
                      style: TextStyle(
                        fontSize: 11.0,
                        fontWeight: FontWeight.bold,
                        color: _showCaptionFindReplace
                            ? Colors.white
                            : Colors.white70,
                      ),
                    ),
                    Icon(
                      _showCaptionFindReplace
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 12.5,
                      color: Colors.white54,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 5),
            Tooltip(
              message:
                  '1-Click Global Timing Shift (+0.1s / -0.1s / Custom Offset / Snap to Playhead)',
              child: InkWell(
                onTap: () => setState(() {
                  _showCaptionTimingShift = !_showCaptionTimingShift;
                  if (_showCaptionTimingShift) _showCaptionFindReplace = false;
                }),
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3),
                  decoration: BoxDecoration(
                    color: _showCaptionTimingShift
                        ? const Color(0xFF06B6D4).withAlpha(36)
                        : StudioTheme.current.bgInput,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: _showCaptionTimingShift
                          ? const Color(0xFF06B6D4)
                          : StudioTheme.current.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule_rounded,
                        size: 11.5,
                        color: _showCaptionTimingShift
                            ? const Color(0xFF22D3EE)
                            : Colors.white70,
                      ),
                      const SizedBox(width: 3.5),
                      Text(
                        'Sync / Shift',
                        style: TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: _showCaptionTimingShift
                              ? Colors.white
                              : Colors.white70,
                        ),
                      ),
                      Icon(
                        _showCaptionTimingShift
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 12.5,
                        color: Colors.white54,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            if (hasQuery)
              Container(
                margin: const EdgeInsets.only(right: 5),
                padding:
                    const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                decoration: BoxDecoration(
                  color: matches.isNotEmpty
                      ? const Color(0xFF22C55E).withAlpha(34)
                      : Colors.redAccent.withAlpha(30),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  matches.isNotEmpty
                      ? '$totalOccurrences in ${matches.length}'
                      : '0 matches',
                  style: TextStyle(
                    fontSize: 11.0,
                    fontWeight: FontWeight.bold,
                    color: matches.isNotEmpty
                        ? const Color(0xFF4ADE80)
                        : Colors.redAccent,
                  ),
                ),
              ),
            Text(
              '$totalBlocks blocks',
              style: const TextStyle(
                fontSize: 11.0,
                fontFamily: 'Consolas',
                color: Colors.white38,
              ),
            ),
          ],
        ),
        if (_showCaptionFindReplace) ...[
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: StudioTheme.current.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: trackAccent.withAlpha(90)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // FIND INPUT + PREV/NEXT JUMP BUTTONS
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _capFindController,
                        enabled: !_isAnyBusy,
                        textDirection: dir,
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: editStyle.isRtl
                              ? 'غلط لفظ تلاش کریں...'
                              : 'Find word or name...',
                          hintStyle: const TextStyle(
                              fontSize: 11.0, color: Colors.white38),
                          prefixIcon: const Icon(Icons.search_rounded,
                              size: 14, color: Colors.white54),
                          prefixIconConstraints:
                              const BoxConstraints(minWidth: 26, minHeight: 26),
                          suffixIcon: hasQuery
                              ? InkWell(
                                  onTap: () {
                                    _capFindController.clear();
                                    setState(() =>
                                        _capFindFilterOnlyMatches = false);
                                  },
                                  child: const Icon(Icons.close_rounded,
                                      size: 13.5, color: Colors.white54),
                                )
                              : null,
                          suffixIconConstraints:
                              const BoxConstraints(minWidth: 24, minHeight: 24),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 6),
                        ),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _jumpCaptionSearchMatch(1),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Previous Match',
                      child: InkWell(
                        onTap: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : () => _jumpCaptionSearchMatch(-1),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 24,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: Icon(Icons.keyboard_arrow_up_rounded,
                              size: 16,
                              color: matches.isNotEmpty
                                  ? Colors.white
                                  : Colors.white24),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Tooltip(
                      message: 'Next Match',
                      child: InkWell(
                        onTap: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : () => _jumpCaptionSearchMatch(1),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          width: 24,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: Icon(Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: matches.isNotEmpty
                                  ? Colors.white
                                  : Colors.white24),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                // REPLACE INPUT
                TextField(
                  controller: _capReplaceController,
                  enabled: !_isAnyBusy,
                  textDirection: dir,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: editStyle.isRtl
                        ? 'درست لفظ لکھیں (خالی = ڈیلیٹ)...'
                        : 'Replace with (empty = remove)...',
                    hintStyle:
                        const TextStyle(fontSize: 11.0, color: Colors.white38),
                    prefixIcon: const Icon(Icons.edit_rounded,
                        size: 13.5, color: Colors.white54),
                    prefixIconConstraints:
                        const BoxConstraints(minWidth: 26, minHeight: 26),
                    suffixIcon: _capReplaceController.text.isNotEmpty
                        ? InkWell(
                            onTap: () {
                              _capReplaceController.clear();
                              setState(() {});
                            },
                            child: const Icon(Icons.close_rounded,
                                size: 13.5, color: Colors.white54),
                          )
                        : null,
                    suffixIconConstraints:
                        const BoxConstraints(minWidth: 24, minHeight: 24),
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  ),
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _replaceAllCaptionMatches(),
                ),
                const SizedBox(height: 6),
                // OPTIONS CHIPS
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    optChip(
                      label: 'Aa',
                      tooltip: 'Case Sensitive (Exact Upper/Lowercase)',
                      active: _capFindCaseSensitive,
                      onTap: () => setState(() =>
                          _capFindCaseSensitive = !_capFindCaseSensitive),
                    ),
                    optChip(
                      label: 'Whole Word',
                      tooltip:
                          'Match complete words only (Urdu & English safe)',
                      active: _capFindWholeWord,
                      onTap: () => setState(
                          () => _capFindWholeWord = !_capFindWholeWord),
                    ),
                    optChip(
                      label: 'Filter List',
                      tooltip: 'Show only matching caption blocks in list below',
                      active: _capFindFilterOnlyMatches,
                      onTap: () => setState(() => _capFindFilterOnlyMatches =
                          !_capFindFilterOnlyMatches),
                    ),
                    if (_extraCaptionTracks.isNotEmpty)
                      optChip(
                        label: 'All Tracks',
                        tooltip:
                            'Search & Replace across C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")} together',
                        active: _capFindAllTracks,
                        onTap: () => setState(
                            () => _capFindAllTracks = !_capFindAllTracks),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // ACTION BUTTONS: REPLACE ONE + REPLACE ALL (1-CLICK)
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: (_isAnyBusy || matches.isEmpty)
                          ? null
                          : _replaceCurrentCaptionMatch,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        minimumSize: const Size(0, 26),
                      ),
                      child:
                          const Text('Replace', style: TextStyle(fontSize: 11.0)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (_isAnyBusy || matches.isEmpty)
                            ? null
                            : _replaceAllCaptionMatches,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: trackAccent,
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 5),
                          minimumSize: const Size(0, 26),
                        ),
                        icon: const Icon(Icons.done_all_rounded, size: 13),
                        label: Text(
                          matches.isEmpty
                              ? 'Replace All'
                              : 'Replace All ($totalOccurrences)',
                          style: const TextStyle(
                              fontSize: 11.0, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (_showCaptionTimingShift) ...[
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: StudioTheme.current.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                  color: const Color(0xFF06B6D4).withAlpha(110)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.sync_alt_rounded,
                        size: 12, color: Color(0xFF22D3EE)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _capShiftAllTracks && _extraCaptionTracks.isNotEmpty
                            ? 'Global Shift (All Tracks)'
                            : 'Global Shift ($activeTrackId)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (_extraCaptionTracks.isNotEmpty)
                      optChip(
                        label: 'All Tracks',
                        tooltip:
                            'Shift C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")} together in sync',
                        active: _capShiftAllTracks,
                        onTap: () => setState(
                            () => _capShiftAllTracks = !_capShiftAllTracks),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // 1-Click Quick Nudge Row: -1s | -0.5s | -0.1s | +0.1s | +0.5s | +1s
                Row(
                  children: [
                    for (final step in const [
                      (label: '-1s', delta: -1.0, neg: true),
                      (label: '-0.5s', delta: -0.5, neg: true),
                      (label: '-0.1s', delta: -0.1, neg: true),
                      (label: '+0.1s', delta: 0.1, neg: false),
                      (label: '+0.5s', delta: 0.5, neg: false),
                      (label: '+1s', delta: 1.0, neg: false),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _shiftCaptionTimings(step.delta),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: step.neg
                                    ? const Color(0xFFF97316).withAlpha(28)
                                    : const Color(0xFF06B6D4).withAlpha(32),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: step.neg
                                      ? const Color(0xFFF97316).withAlpha(115)
                                      : const Color(0xFF06B6D4).withAlpha(120),
                                  width: 0.9,
                                ),
                              ),
                              child: Text(
                                step.label,
                                style: TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'Consolas',
                                  color: step.neg
                                      ? const Color(0xFFFDBA74)
                                      : const Color(0xFF67E8F9),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                // Custom Offset Input + Apply Button
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _capShiftController,
                        enabled: !_isAnyBusy,
                        keyboardType: const TextInputType.numberWithOptions(
                          signed: true,
                          decimal: true,
                        ),
                        style: const TextStyle(
                          fontSize: 11,
                          fontFamily: 'Consolas',
                          color: Colors.white,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'Offset sec (e.g. -0.35 or +1.2)',
                          hintStyle:
                              TextStyle(fontSize: 11.0, color: Colors.white38),
                          prefixIcon: Icon(Icons.tune_rounded,
                              size: 13.5, color: Colors.white54),
                          prefixIconConstraints:
                              BoxConstraints(minWidth: 26, minHeight: 26),
                          contentPadding:
                              EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        ),
                        onSubmitted: (_) => _applyCustomCaptionShift(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Shift Earlier by Custom Amount (-)',
                      child: OutlinedButton(
                        onPressed: _isAnyBusy
                            ? null
                            : () => _applyCustomCaptionShift(multiplier: -1.0),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFFDBA74),
                          side: BorderSide(
                              color: const Color(0xFFF97316).withAlpha(120)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text('-',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 3),
                    Tooltip(
                      message: 'Shift Later by Custom Amount (+)',
                      child: OutlinedButton(
                        onPressed: _isAnyBusy
                            ? null
                            : () => _applyCustomCaptionShift(multiplier: 1.0),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF67E8F9),
                          side: BorderSide(
                              color: const Color(0xFF06B6D4).withAlpha(125)),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 5),
                          minimumSize: const Size(0, 28),
                        ),
                        child: const Text('+',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 4),
                    ElevatedButton(
                      onPressed:
                          _isAnyBusy ? null : () => _applyCustomCaptionShift(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF06B6D4),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 5),
                        minimumSize: const Size(0, 28),
                      ),
                      child: const Text('Apply',
                          style: TextStyle(
                              fontSize: 11.0, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                // 1-Click Snap Selected/First Caption to Current Playhead!
                OutlinedButton.icon(
                  onPressed: _isAnyBusy ? null : _snapCaptionTrackToPlayhead,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFACC15),
                    side: BorderSide(
                        color: const Color(0xFFFACC15).withAlpha(115)),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    minimumSize: const Size(0, 26),
                  ),
                  icon: const Icon(Icons.my_location_rounded, size: 12.5),
                  label: Text(
                    'Snap ${_selectedCaption != null ? "Selected" : "#1"} Start -> Playhead (${_currentSec.toStringAsFixed(2)}s)',
                    style: const TextStyle(
                        fontSize: 11.0, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }


  Widget _buildViralCaptionPresetsGrid(String activeTrackId) {
    final activePreset = _activeCaptionPresetByTrack[activeTrackId];
    const presets = <({
      String id,
      String title,
      String sample,
      String sampleAccent,
      Color textCol,
      Color accentCol,
      Color? boxCol,
      bool glow,
      bool isDual,
      bool isRtl,
    })>[
      (
        id: 'hormozi',
        title: 'Hormozi',
        sample: 'MAKE IT ',
        sampleAccent: 'VIRAL',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF22C55E),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'capcut_neon',
        title: 'CapCut Neon',
        sample: 'GLOW ',
        sampleAccent: 'NEON',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF06B6D4),
        boxCol: null,
        glow: true,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'urdu_nastaleeq',
        title: 'Urdu Box',
        sample: 'خوبصورت ',
        sampleAccent: 'اردو',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFFFACC15),
        boxCol: Color(0xCC000000),
        glow: false,
        isDual: false,
        isRtl: true,
      ),
      (
        id: 'cinematic_dual',
        title: 'Cinematic Dual',
        sample: 'English Line',
        sampleAccent: 'اردو ترجمہ',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFFFDE047),
        boxCol: Color(0x99000000),
        glow: false,
        isDual: true,
        isRtl: false,
      ),
      (
        id: 'mrbeast_pop',
        title: 'MrBeast Pop',
        sample: 'EPIC ',
        sampleAccent: 'WIN!',
        textCol: Color(0xFFFACC15),
        accentCol: Color(0xFFEF4444),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'podcast_pill',
        title: 'Highlight Pill',
        sample: 'PODCAST ',
        sampleAccent: 'PILL',
        textCol: Color(0xFF0B1120),
        accentCol: Color(0xFF0B1120),
        boxCol: Color(0xFFFACC15),
        glow: false,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'glitch_tech',
        title: 'Glitch Tech',
        sample: 'CYBER ',
        sampleAccent: 'AI',
        textCol: Color(0xFFE0F2FE),
        accentCol: Color(0xFFEC4899),
        boxCol: Color(0xB3090E1A),
        glow: true,
        isDual: false,
        isRtl: false,
      ),
      (
        id: 'minimal_clean',
        title: 'Minimal Clean',
        sample: 'Clean ',
        sampleAccent: 'Slide',
        textCol: Color(0xFFFFFFFF),
        accentCol: Color(0xFF38BDF8),
        boxCol: null,
        glow: false,
        isDual: false,
        isRtl: false,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_fix_high_rounded,
                size: 12, color: Color(0xFFFACC15)),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                'Style Presets ($activeTrackId)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.0,
                  fontWeight: FontWeight.bold,
                  color: Colors.white70,
                ),
              ),
            ),
            Tooltip(
              message:
                  'Save current $activeTrackId caption font, colors, box & position as a reusable 1-Click Custom Preset',
              child: InkWell(
                onTap: _isAnyBusy ? null : _showSaveCustomCaptionPresetDialog,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF06B6D4).withAlpha(32),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                        color: const Color(0xFF06B6D4).withAlpha(140)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bookmark_add_rounded,
                          size: 10.5, color: Color(0xFF22D3EE)),
                      SizedBox(width: 3),
                      Text(
                        '+ Save Style',
                        style: TextStyle(
                          fontSize: 11.0,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF22D3EE),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: presets.length,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 5,
            crossAxisSpacing: 5,
            childAspectRatio: 2.75,
          ),
          itemBuilder: (ctx, i) {
            final pr = presets[i];
            final isSel = activePreset == pr.id;
            return InkWell(
              onTap: _isAnyBusy ? null : () => _applyViralCaptionPreset(pr.id),
              borderRadius: BorderRadius.circular(7),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: isSel
                      ? pr.accentCol.withAlpha(32)
                      : StudioTheme.current.bgInput,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: isSel ? pr.accentCol : StudioTheme.current.border,
                    width: isSel ? 1.4 : 0.9,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        padding: pr.boxCol != null
                            ? const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1)
                            : EdgeInsets.zero,
                        decoration: pr.boxCol != null
                            ? BoxDecoration(
                                color: pr.boxCol,
                                borderRadius: BorderRadius.circular(
                                    pr.id == 'podcast_pill' ? 10 : 4),
                              )
                            : null,
                        child: pr.isDual
                            ? Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    pr.sampleAccent,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.bold,
                                      color: pr.accentCol,
                                      height: 1.05,
                                    ),
                                  ),
                                  Text(
                                    pr.sample,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.w600,
                                      color: pr.textCol,
                                      height: 1.05,
                                    ),
                                  ),
                                ],
                              )
                            : RichText(
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textDirection: pr.isRtl
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                text: TextSpan(
                                  style: TextStyle(
                                    fontSize: 11.0,
                                    fontWeight: FontWeight.w900,
                                    color: pr.textCol,
                                    shadows: pr.glow
                                        ? [
                                            Shadow(
                                              color: pr.accentCol,
                                              blurRadius: 8,
                                            ),
                                          ]
                                        : const [
                                            Shadow(
                                              color: Colors.black,
                                              blurRadius: 2,
                                            ),
                                          ],
                                  ),
                                  children: [
                                    TextSpan(text: pr.sample),
                                    TextSpan(
                                      text: pr.sampleAccent,
                                      style: TextStyle(
                                        color: pr.id == 'mrbeast_pop'
                                            ? Colors.white
                                            : pr.accentCol,
                                        backgroundColor: pr.id == 'mrbeast_pop'
                                            ? pr.accentCol
                                            : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (isSel) ...[
                          Icon(Icons.check_circle_rounded,
                              size: 9.5, color: pr.accentCol),
                          const SizedBox(width: 3),
                        ],
                        Flexible(
                          child: Text(
                            pr.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight:
                                  isSel ? FontWeight.bold : FontWeight.w500,
                              color: isSel ? Colors.white : Colors.white60,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        if (_customCaptionPresets.isNotEmpty) ...[
          const SizedBox(height: 7),
          Row(
            children: [
              const Icon(Icons.bookmarks_rounded,
                  size: 11.5, color: Color(0xFF22D3EE)),
              const SizedBox(width: 4),
              Text(
                'My Custom Presets (${_customCaptionPresets.length})',
                style: const TextStyle(
                  fontSize: 11.0,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22D3EE),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final cp in _customCaptionPresets)
                () {
                  final isSel = activePreset == cp.id;
                  final tCol = ColorUtils.parseColor(cp.style.textColorHex,
                      fallback: Colors.white);
                  final hiCol = ColorUtils.parseColor(
                      cp.style.karaokeHighlightColorHex,
                      fallback: const Color(0xFF06B6D4));
                  final hasBox =
                      cp.style.hasBackgroundBox && cp.style.bgOpacity > 0.02;
                  final bCol = ColorUtils.parseColor(cp.style.bgColorHex,
                          fallback: Colors.black)
                      .withOpacity(cp.style.bgOpacity.clamp(0.15, 1.0));
                  return InkWell(
                    onTap: _isAnyBusy
                        ? null
                        : () => _applyCustomCaptionPreset(cp),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(7, 4, 4, 4),
                      decoration: BoxDecoration(
                        color: isSel
                            ? hiCol.withAlpha(32)
                            : StudioTheme.current.bgInput,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isSel ? hiCol : StudioTheme.current.border,
                          width: isSel ? 1.3 : 0.9,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: hasBox ? bCol : Colors.transparent,
                              borderRadius: BorderRadius.circular(3),
                              border: Border.all(
                                color: hasBox
                                    ? Colors.white24
                                    : Colors.white.withAlpha(30),
                                width: 0.7,
                              ),
                            ),
                            child: Text(
                              'Aa',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: tCol,
                              ),
                            ),
                          ),
                          const SizedBox(width: 5),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 110),
                            child: Text(
                              cp.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight:
                                    isSel ? FontWeight.bold : FontWeight.w500,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 3),
                          Tooltip(
                            message: 'Delete "${cp.name}"',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => _deleteCustomCaptionPreset(cp),
                              borderRadius: BorderRadius.circular(10),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: Icon(Icons.close_rounded,
                                    size: 11, color: Colors.white54),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ],
      ],
    );
  }


  Widget _buildTextAndCaptionsTab(bool hasVideos) {
    final selLayer = _selectedLayer;
    final isEditingTextLayer = selLayer != null && selLayer.type == 'text';
    final modelReady = AiToolsService.isModelReady(_whisperModel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        () {
          final activeTrackId = _activeCaptionTrackId;
          final isC1 = activeTrackId == 'C1';
          final editCaps = _editingCaptions;
          final editStyle = _editingCaptionStyle;
          final editLang = _editingCaptionLang;
          final editMaxWords = _editingMaxWords;
          final editFontFam = _editingCaptionFontFamily;
          final trackAccent = _captionTrackColor(activeTrackId);
          final hasC2 = _findExtraCaptionTrack('C2') != null;
          final hasC3 = _findExtraCaptionTrack('C3') != null;

          return _buildToolCard(
            'Multi-Track Captions ($activeTrackId • C1 / C2 / C3)',
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // MULTI-TRACK SWITCHER BAR: [ C1 ] [ C2 ] [ C3 ] + Add Track
                Row(
                  children: [
                    for (final tid in [
                      'C1',
                      for (final t in _extraCaptionTracks) t.id,
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: () {
                            final isSel = activeTrackId == tid;
                            final col = _captionTrackColor(tid);
                            final tr = tid == 'C1'
                                ? null
                                : _findExtraCaptionTrack(tid);
                            final cnt =
                                tr != null ? tr.captions.length : _captions.length;
                            final langTag =
                                (tr != null ? tr.languageCode : _whisperLang)
                                    .toUpperCase();
                            return InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => setState(
                                      () => _activeCaptionTrackId = tid),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 5),
                                decoration: BoxDecoration(
                                  color: isSel
                                      ? col.withAlpha(36)
                                      : StudioTheme.current.bgInput,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isSel
                                        ? col
                                        : StudioTheme.current.border,
                                    width: isSel ? 1.4 : 0.9,
                                  ),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '$tid',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: isSel ? col : Colors.white70,
                                      ),
                                    ),
                                    const SizedBox(width: 3),
                                    Flexible(
                                      child: Text(
                                        cnt > 0 ? '($cnt)' : langTag,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.0,
                                          color: Colors.white54,
                                        ),
                                      ),
                                    ),
                                    if (tid != 'C1') ...[
                                      const SizedBox(width: 3),
                                      InkWell(
                                        onTap: _isAnyBusy
                                            ? null
                                            : () =>
                                                _deleteExtraCaptionTrack(tid),
                                        child: const Icon(Icons.close_rounded,
                                            size: 11, color: Colors.white54),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            );
                          }(),
                        ),
                      ),
                    if (!hasC2 || !hasC3)
                      Tooltip(
                        message:
                            'Add ${!hasC2 ? "C2" : "C3"} Multi-Language Caption Layer (Own Font, Color & Y-Pos)',
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () => _addExtraCaptionTrack(),
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.accent.withAlpha(24),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: StudioTheme.current.accent.withAlpha(110),
                              ),
                            ),
                            child: Text(
                              '+ ${!hasC2 ? "C2" : "C3"}',
                              style: TextStyle(
                                fontSize: 11.0,
                                fontWeight: FontWeight.bold,
                                color: StudioTheme.current.accentSoft,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message:
                            'Search all 99 Whisper Languages + Saraiki, Pashto, Sindhi, Punjabi, Bengali, Marathi & Roman Modes',
                        child: InkWell(
                          onTap: _isAnyBusy ? null : _openLanguagePicker,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 36,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                  color: StudioTheme.current.border),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.translate_rounded,
                                    size: 13.5, color: trackAccent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    AiToolsService
                                            .supportedLanguages[editLang] ??
                                        editLang,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 4.5, vertical: 1),
                                  decoration: BoxDecoration(
                                    color: trackAccent.withAlpha(28),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${AiToolsService.supportedLanguages.length}',
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.bold,
                                      color: trackAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 102,
                      child: DropdownButtonFormField<int>(
                        value: const [0, 1, 2, 3, 4, 5, 6]
                                .contains(editMaxWords)
                            ? editMaxWords
                            : 4,
                        isDense: true,
                        isExpanded: true,
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.white),
                        decoration:
                            const InputDecoration(labelText: 'Words/Line'),
                        items: const [
                          DropdownMenuItem(value: 1, child: Text('1 Word')),
                          DropdownMenuItem(value: 2, child: Text('2 Words')),
                          DropdownMenuItem(value: 3, child: Text('3 Words')),
                          DropdownMenuItem(value: 4, child: Text('4 Words')),
                          DropdownMenuItem(value: 5, child: Text('5 Words')),
                          DropdownMenuItem(value: 6, child: Text('6 Words')),
                          DropdownMenuItem(value: 0, child: Text('Full Line')),
                        ],
                        onChanged: _isAnyBusy
                            ? null
                            : (v) => _applyLiveWordsPerLine(v ?? 4),
                      ),
                    ),
                  ],
                ),
                if (editCaps.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '$activeTrackId Words:',
                        style: const TextStyle(
                            fontSize: 11.0, color: Colors.white60),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Row(
                          children: [
                            for (final opt in const [
                              (val: 1, label: '1W'),
                              (val: 2, label: '2W'),
                              (val: 3, label: '3W'),
                              (val: 4, label: '4W'),
                              (val: 5, label: '5W'),
                              (val: 6, label: '6W'),
                              (val: 0, label: 'Full'),
                            ])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 2.5),
                                  child: InkWell(
                                    onTap: _isAnyBusy
                                        ? null
                                        : () => _applyLiveWordsPerLine(opt.val),
                                    borderRadius: BorderRadius.circular(4),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 3.5),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: editMaxWords == opt.val
                                            ? trackAccent.withAlpha(45)
                                            : StudioTheme.current.bgInput,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: editMaxWords == opt.val
                                              ? trackAccent
                                              : StudioTheme.current.border,
                                          width:
                                              editMaxWords == opt.val ? 1.2 : 0.8,
                                        ),
                                      ),
                                      child: Text(
                                        opt.label,
                                        style: TextStyle(
                                          fontSize: 11.0,
                                          fontWeight: editMaxWords == opt.val
                                              ? FontWeight.bold
                                              : FontWeight.w500,
                                          color: editMaxWords == opt.val
                                              ? trackAccent
                                              : Colors.white60,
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
                ],
                if (isC1) ...[
                  const SizedBox(height: 7),
                  DropdownButtonFormField<String>(
                    value: AiToolsService.whisperModels
                            .containsKey(_whisperModel)
                        ? _whisperModel
                        : 'small',
                    isDense: true,
                    isExpanded: true,
                    style: const TextStyle(fontSize: 11.5, color: Colors.white),
                    decoration:
                        const InputDecoration(labelText: 'Whisper Model'),
                    items: AiToolsService.whisperModels.entries
                        .map((e) => DropdownMenuItem(
                              value: e.key,
                              child:
                                  Text(e.value, overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: _isAnyBusy
                        ? null
                        : (v) => setState(() => _whisperModel = v ?? 'small'),
                  ),
                  if (!modelReady && !_isCaptioning) ...[
                    const SizedBox(height: 6),
                    OutlinedButton.icon(
                      onPressed:
                          _isAnyBusy ? null : _handleDownloadWhisperModelOnly,
                      icon: const Icon(Icons.cloud_download_rounded,
                          size: 13, color: Colors.amberAccent),
                      label: Text('Download $_whisperModel',
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                  ],
                ],
                const SizedBox(height: 6),
                if (_isCaptioning)
                  ElevatedButton.icon(
                    onPressed: _handleCancelActiveAiTask,
                    icon: const Icon(Icons.stop_circle_rounded, size: 14),
                    label: Text('Cancel (${(_progress * 100).round()}%)'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                    ),
                  )
                else if (isC1)
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: (_isAnyBusy || !hasVideos)
                              ? null
                              : _handleGenerateCaptionsToTrack,
                          icon: const Icon(Icons.closed_caption_rounded,
                              size: 13.5),
                          label: Text(
                              modelReady ? 'Generate C1' : 'Download & C1'),
                        ),
                      ),
                      const SizedBox(width: 5),
                      OutlinedButton.icon(
                        onPressed: _isAnyBusy ? null : _importSrtToTimeline,
                        icon: const Icon(Icons.upload_file_rounded, size: 13),
                        label: const Text('.SRT'),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: trackAccent,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: (_isAnyBusy || _captions.isEmpty)
                              ? null
                              : () => _handleTranslateToTrack(
                                  targetTrackId: activeTrackId),
                          icon: const Icon(Icons.g_translate_rounded, size: 14),
                          label: Text(
                            editCaps.isEmpty
                                ? 'Translate C1 -> $activeTrackId'
                                : 'Re-Translate C1 -> $activeTrackId',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      OutlinedButton.icon(
                        onPressed: _isAnyBusy ? null : _importSrtToTimeline,
                        icon: const Icon(Icons.upload_file_rounded, size: 13),
                        label: const Text('.SRT'),
                      ),
                    ],
                  ),
                // 1-Click Auto-Translate Shortcut when on C1 (Dual/Triple Subtitles in 1 Click!)
                if (isC1 && _captions.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message:
                              '1-Click Auto-Translate C1 into C2 or C3 with its OWN font, color & Y-position (e.g. Urdu + English + Pashto)!',
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF22D3EE),
                              side: BorderSide(
                                color:
                                    const Color(0xFF22D3EE).withAlpha(150),
                              ),
                            ),
                            onPressed: _isAnyBusy
                                ? null
                                : () => _handleTranslateToTrack(
                                      targetTrackId: !hasC2
                                          ? 'C2'
                                          : (!hasC3 ? 'C3' : 'C2'),
                                    ),
                            icon: const Icon(Icons.g_translate_rounded,
                                size: 13.5),
                            label: Text(
                              !hasC2
                                  ? 'Auto-Translate -> +C2'
                                  : (!hasC3
                                      ? 'Auto-Translate -> +C3'
                                      : 'Translate -> C2'),
                              style: const TextStyle(fontSize: 11.0),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Tooltip(
                        message:
                            'Fix existing C1 captions with Gemini without re-running Whisper (Ctrl+Z to Undo)',
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFFACC15),
                            side: BorderSide(
                              color: const Color(0xFFFACC15).withAlpha(130),
                            ),
                          ),
                          onPressed:
                              _isAnyBusy ? null : _handleFixC1WithGemini,
                          icon: const Icon(Icons.auto_awesome_rounded,
                              size: 13),
                          label: const Text('Fix AI',
                              style: TextStyle(fontSize: 11.0)),
                        ),
                      ),
                    ],
                  ),
                ] else if (!isC1 && editCaps.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: trackAccent,
                      side: BorderSide(color: trackAccent.withAlpha(140)),
                    ),
                    onPressed: _isAnyBusy ? null : _handleFixC1WithGemini,
                    icon: const Icon(Icons.auto_awesome_rounded, size: 13.5),
                    label: Text(
                      'Fix $activeTrackId with Gemini (${editCaps.length})',
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                StudioCompactToggle(
                  label: 'With Emojis (Auto Context ✨)',
                  subtitle: 'Auto-add matching emojis (🌍 😂 🔥 ❤️) on captions',
                  value: _autoEmojis,
                  activeColor: const Color(0xFFFACC15),
                  enabled: !_isAnyBusy,
                  onChanged: (v) {
                    setState(() {
                      _autoEmojis = v;
                      AiToolsService.enableAutoEmojis = v;
                    });
                    AiToolsService.saveGeminiSettings();
                  },
                ),
                if (_autoEmojis || editCaps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: StudioTheme.current.bgInput,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(65),
                      ),
                    ),
                    child: Row(
                      children: [
                        for (final opt in const [
                          (
                            id: 'low',
                            label: 'Low',
                            hint: 'Sparse (~30% highlights only)'
                          ),
                          (
                            id: 'medium',
                            label: 'Medium',
                            hint: 'Balanced (~60% expressive lines)'
                          ),
                          (
                            id: 'every',
                            label: 'Every Line',
                            hint: 'Viral Kalakar style (~100% — 1 emoji/line)'
                          ),
                        ])
                          Expanded(
                            child: Tooltip(
                              message: opt.hint,
                              child: InkWell(
                                onTap: _isAnyBusy
                                    ? null
                                    : () {
                                        setState(() {
                                          _autoEmojiDensity = opt.id;
                                          AiToolsService.autoEmojiDensity =
                                              opt.id;
                                          _statusMessage =
                                              'Emoji Density: ${opt.label} (${opt.hint})';
                                        });
                                        AiToolsService.saveGeminiSettings();
                                      },
                                borderRadius: BorderRadius.circular(5),
                                child: Container(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 4.5),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: _autoEmojiDensity == opt.id
                                        ? const Color(0xFFFACC15).withAlpha(42)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(
                                      color: _autoEmojiDensity == opt.id
                                          ? const Color(0xFFFACC15)
                                          : Colors.transparent,
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Text(
                                    opt.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: _autoEmojiDensity == opt.id
                                          ? FontWeight.bold
                                          : FontWeight.w500,
                                      color: _autoEmojiDensity == opt.id
                                          ? const Color(0xFFFDE047)
                                          : Colors.white60,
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
                if (editCaps.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  () {
                    final hasTrackEmojis = editCaps
                        .any((c) => AiToolsService.hasAnyEmoji(c.text));
                    return Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message:
                                'Add context-matched emojis (🌍 😂 🔥 ❤️) to existing $activeTrackId captions without re-running Whisper (Ctrl+Z Undo)',
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFDE047),
                                side: BorderSide(
                                  color:
                                      const Color(0xFFFACC15).withAlpha(135),
                                ),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 5),
                                minimumSize: const Size(0, 27),
                              ),
                              onPressed: _isAnyBusy
                                  ? null
                                  : _handleAddEmojisToActiveTrack,
                              icon: const Icon(
                                  Icons.emoji_emotions_rounded,
                                  size: 13),
                              label: Text(
                                hasTrackEmojis
                                    ? 'Refresh $activeTrackId (${AiToolsService.emojiDensityLabel(_autoEmojiDensity)}) ✨'
                                    : '+ Add Emojis (${AiToolsService.emojiDensityLabel(_autoEmojiDensity)}) ✨',
                                style: const TextStyle(
                                    fontSize: 11.0,
                                    fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                        if (hasTrackEmojis) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message:
                                'Remove all emojis cleanly from $activeTrackId (Ctrl+Z Undo)',
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white70,
                                side: BorderSide(
                                    color: Colors.white.withAlpha(45)),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 5),
                                minimumSize: const Size(0, 27),
                              ),
                              onPressed: _isAnyBusy
                                  ? null
                                  : _handleStripEmojisFromActiveTrack,
                              icon: const Icon(Icons.cleaning_services_rounded,
                                  size: 12),
                              label: const Text('No Emoji',
                                  style: TextStyle(fontSize: 11.0)),
                            ),
                          ),
                        ],
                      ],
                    );
                  }(),
                ],
                const SizedBox(height: 6),
                TranscriptionEngineSettingsCard(
                  isBusy: _isAnyBusy,
                  onStatus: _setStatus,
                  onChanged: () => setState(() {}),
                ),
                const SizedBox(height: 4),
                StudioCompactToggle(
                  label: 'Gemini AI Proofread & Translate',
                  subtitle: 'High-accuracy regional spelling & translation',
                  value: _geminiProofread,
                  activeColor: const Color(0xFF06B6D4),
                  enabled: !_isAnyBusy,
                  onChanged: (v) {
                    setState(() {
                      _geminiProofread = v;
                      AiToolsService.enableGeminiProofread = v;
                    });
                    AiToolsService.saveGeminiSettings();
                  },
                ),
                if (_geminiProofread) ...[
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _geminiKeyController,
                          obscureText: true,
                          style: const TextStyle(fontSize: 11),
                          decoration: const InputDecoration(
                            labelText: 'Gemini Free API Key (AIza...)',
                            prefixIcon: Icon(Icons.key_rounded,
                                size: 14, color: Color(0xFF06B6D4)),
                          ),
                          onChanged: (v) {
                            AiToolsService.geminiApiKey = v.trim();
                            AiToolsService.saveGeminiSettings();
                          },
                        ),
                      ),
                      const SizedBox(width: 5),
                      Tooltip(
                        message: 'Test Gemini API Key right now',
                        child: OutlinedButton(
                          onPressed: _isAnyBusy
                              ? null
                              : () async {
                                  AiToolsService.geminiApiKey =
                                      _geminiKeyController.text.trim();
                                  AiToolsService.saveGeminiSettings();
                                  _setStatus('Testing Gemini API Key...');
                                  final res =
                                      await AiToolsService.testGeminiApiKey();
                                  if (!mounted) return;
                                  _setStatus(
                                      res.message.replaceAll('\n', ' • '));
                                  showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      backgroundColor: StudioTheme.current.bgPanel,
                                      title: Row(
                                        children: [
                                          Icon(
                                            res.ok
                                                ? Icons.check_circle_rounded
                                                : Icons.error_outline_rounded,
                                            size: 18,
                                            color: res.ok
                                                ? Colors.greenAccent
                                                : Colors.redAccent,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            res.ok
                                                ? 'Gemini API Connected'
                                                : 'Gemini API Diagnostic',
                                            style:
                                                const TextStyle(fontSize: 13.5),
                                          ),
                                        ],
                                      ),
                                      content: SizedBox(
                                        width: 420,
                                        child: SelectableText(
                                          res.message,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontFamily: 'Consolas',
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      actions: [
                                        TextButton.icon(
                                          onPressed: () {
                                            Clipboard.setData(ClipboardData(
                                                text: res.message));
                                            Navigator.pop(ctx);
                                          },
                                          icon: const Icon(Icons.copy_rounded,
                                              size: 14),
                                          label: const Text('Copy'),
                                        ),
                                        ElevatedButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          child: const Text('OK'),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF06B6D4),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 7),
                            minimumSize: const Size(0, 32),
                          ),
                          child: const Text('Test',
                              style: TextStyle(
                                  fontSize: 11.0, fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message:
                              'Active Gemini model used by the AI Agent (automatic fallback enabled)',
                          child: Text(
                            'Active: ${AiToolsService.activeGeminiModelDisplay}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xFF94A3B8),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Tooltip(
                        message:
                            'Fetch and rank latest Gemini generateContent models (bypasses 24h cache)',
                        child: OutlinedButton.icon(
                          onPressed: _isAnyBusy || _refreshingGeminiModels
                              ? null
                              : _handleRefreshGeminiModels,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF06B6D4),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 5),
                            minimumSize: const Size(0, 27),
                          ),
                          icon: _refreshingGeminiModels
                              ? const SizedBox(
                                  width: 11,
                                  height: 11,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 1.5,
                                    color: Color(0xFF06B6D4),
                                  ),
                                )
                              : const Icon(Icons.refresh_rounded, size: 13),
                          label: const Text(
                            'Refresh Models',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  TextField(
                    controller: _geminiModelConfigUrlController,
                    style: const TextStyle(fontSize: 11),
                    decoration: const InputDecoration(
                      labelText: 'Remote model config URL (optional HTTPS)',
                      prefixIcon: Icon(Icons.link_rounded,
                          size: 14, color: Color(0xFF06B6D4)),
                    ),
                    onChanged: (v) {
                      AiToolsService.remoteModelConfigUrl = v;
                      AiToolsService.saveGeminiSettings();
                    },
                  ),
                  const SizedBox(height: 4),
                ],
                const SizedBox(height: 6),
                _buildViralCaptionPresetsGrid(activeTrackId),
                const SizedBox(height: 7),
                DropdownButtonFormField<String>(
                  value: CaptionTrackStyle.animationTemplates
                          .containsKey(editStyle.animationTemplate)
                      ? editStyle.animationTemplate
                      : 'karaoke',
                  isDense: true,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  decoration: InputDecoration(
                      labelText: '$activeTrackId Animation Style'),
                  items: CaptionTrackStyle.animationTemplates.entries
                      .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value,
                              overflow: TextOverflow.ellipsis)))
                      .toList(),
                  onChanged: _isAnyBusy
                      ? null
                      : (v) {
                          _pushHistory();
                          setState(() =>
                              editStyle.animationTemplate = v ?? 'karaoke');
                        },
                ),
                if (editStyle.usesHighlightColor) ...[
                  const SizedBox(height: 6),
                  StudioColorSwatchButton(
                    label: '$activeTrackId Highlight / Accent',
                    color: ColorUtils.parseColor(
                        editStyle.karaokeHighlightColorHex,
                        fallback: const Color(0xFF06B6D4)),
                    enabled: !_isAnyBusy,
                    onColorPicked: (c) {
                      _pushHistory();
                      setState(() {
                        final hex = ColorUtils.toHex(c);
                        if (isC1) _karaokeHighlightColor = hex;
                        editStyle.karaokeHighlightColorHex = hex;
                      });
                    },
                  ),
                ],
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message:
                            'Open 100+ Categorized Fonts for $activeTrackId (Urdu Nastaleeq, Hindi, Reels, Cinematic & System)',
                        child: InkWell(
                          onTap: _isAnyBusy ? null : _openCaptionFontPicker,
                          borderRadius: BorderRadius.circular(6),
                          child: Container(
                            height: 32,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: StudioTheme.current.border,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(Icons.font_download_rounded,
                                    size: 13.5, color: trackAccent),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    editStyle.customFontPath != null
                                        ? StudioFontManager.displayNameForPath(
                                            editStyle.customFontPath,
                                            fallback: editStyle.fontPresetName,
                                          )
                                        : editStyle.fontPresetName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontFamily: editFontFam,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 5, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: trackAccent.withAlpha(30),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    '${StudioFontManager.allFonts.length} Fonts',
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.bold,
                                      color: trackAccent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    OutlinedButton(
                      onPressed: _isAnyBusy
                          ? null
                          : () => _pickSingleFile(
                                FileType.custom,
                                ['ttf', 'otf'],
                                (path) => _loadCustomCaptionFont(path),
                              ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 9),
                      ),
                      child: const Text('TTF', style: TextStyle(fontSize: 11.0)),
                    ),
                  ],
                ),
                if (!StudioFontManager.isProPackFullyDownloaded ||
                    _isDownloadingFonts) ...[
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    onPressed: _isAnyBusy && !_isDownloadingFonts
                        ? null
                        : _handleDownloadProFontsFromTab,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _isDownloadingFonts
                          ? Colors.redAccent
                          : StudioTheme.current.accentSoft,
                      side: BorderSide(
                        color: (_isDownloadingFonts
                                ? Colors.redAccent
                                : StudioTheme.current.accent)
                            .withAlpha(130),
                      ),
                    ),
                    icon: Icon(
                      _isDownloadingFonts
                          ? Icons.stop_circle_rounded
                          : Icons.cloud_download_rounded,
                      size: 13.5,
                    ),
                    label: Text(
                      _isDownloadingFonts
                          ? 'Stop Font Download (${(_progress * 100).round()}%)'
                          : 'Download Pro Font Pack (${StudioFontManager.proPackDownloadedCount}/${StudioFontManager.proPackTotalCount} • ~15 MB)',
                      style: const TextStyle(fontSize: 11.0),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: 'Text Color',
                        color: ColorUtils.parseColor(editStyle.textColorHex),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) {
                          _pushHistory();
                          setState(() =>
                              editStyle.textColorHex = ColorUtils.toHex(c));
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioColorSwatchButton(
                        label: editStyle.hasBackgroundBox
                            ? 'Box Color'
                            : 'Box (OFF)',
                        color: ColorUtils.parseColor(editStyle.bgColorHex,
                            fallback: Colors.black),
                        enabled: !_isAnyBusy,
                        onColorPicked: (c) {
                          _pushHistory();
                          setState(() {
                            editStyle.bgColorHex = ColorUtils.toHex(c);
                            editStyle.hasBackgroundBox = true;
                          });
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Bold (B)',
                        value: editStyle.isBold,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isBold = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Italic (I)',
                        value: editStyle.isItalic,
                        activeColor: const Color(0xFFA855F7),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isItalic = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Shadow',
                        value: editStyle.hasShadow,
                        activeColor: const Color(0xFFFACC15),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.hasShadow = v);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Stroke',
                        value: editStyle.hasStroke,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.hasStroke = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'BG Box',
                        value: editStyle.hasBackgroundBox,
                        activeColor: const Color(0xFFA855F7),
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() {
                            editStyle.hasBackgroundBox = v;
                            if (v && editStyle.bgOpacity < 0.08) {
                              editStyle.bgOpacity = 0.65;
                            }
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'RTL',
                        value: editStyle.isRtl,
                        activeColor: trackAccent,
                        enabled: !_isAnyBusy,
                        boxed: true,
                        onChanged: (v) {
                          _pushHistory();
                          setState(() => editStyle.isRtl = v);
                        },
                      ),
                    ),
                  ],
                ),
                if (editStyle.hasShadow) ...[
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.fromLTRB(7, 5, 7, 2),
                    decoration: BoxDecoration(
                      color: StudioTheme.current.bgInput,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFFFACC15).withAlpha(65),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        StudioColorSwatchButton(
                          label: 'Shadow Color',
                          color: ColorUtils.parseColor(
                              editStyle.shadowColorHex,
                              fallback: Colors.black),
                          enabled: !_isAnyBusy,
                          onColorPicked: (c) {
                            _pushHistory();
                            setState(() =>
                                editStyle.shadowColorHex = ColorUtils.toHex(c));
                          },
                        ),
                        Row(
                          children: [
                            SizedBox(
                              width: 72,
                              child: Text(
                                'Depth: ${editStyle.shadowDistance.toStringAsFixed(1)}',
                                style: const TextStyle(
                                    fontSize: 11.0, color: Colors.white70),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: editStyle.shadowDistance.clamp(0.0, 16.0),
                                min: 0.0,
                                max: 16.0,
                                divisions: 32,
                                activeColor: const Color(0xFFFACC15),
                                onChanged: _isAnyBusy
                                    ? null
                                    : (v) {
                                        setState(() =>
                                            editStyle.shadowDistance = v);
                                        _markHistoryDirty();
                                      },
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            SizedBox(
                              width: 72,
                              child: Text(
                                'Blur: ${editStyle.shadowBlur.toStringAsFixed(1)}px',
                                style: const TextStyle(
                                    fontSize: 11.0, color: Colors.white70),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: editStyle.shadowBlur.clamp(0.0, 20.0),
                                min: 0.0,
                                max: 20.0,
                                divisions: 40,
                                activeColor: const Color(0xFFFACC15),
                                onChanged: _isAnyBusy
                                    ? null
                                    : (v) {
                                        setState(
                                            () => editStyle.shadowBlur = v);
                                        _markHistoryDirty();
                                      },
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (editStyle.hasBackgroundBox) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        'Box Opacity: ${(editStyle.bgOpacity * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 11.0, color: Colors.white70),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Slider(
                          value: editStyle.bgOpacity.clamp(0.0, 1.0),
                          min: 0.0,
                          max: 1.0,
                          divisions: 20,
                          activeColor: const Color(0xFFA855F7),
                          onChanged: _isAnyBusy
                              ? null
                              : (v) {
                                  setState(() {
                                    // Keep hasBackgroundBox true so bar stays visible at 0%
                                    editStyle.bgOpacity = v;
                                  });
                                  _markHistoryDirty();
                                },
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 5),
                // Unlimited Font Size (10..160px slider + quick size chips + custom up to 300px)
                Row(
                  children: [
                    Text(
                      '$activeTrackId Size: ${editStyle.fontSize.round()}px',
                      style: const TextStyle(
                          fontSize: 11.0, fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    for (final presetSz in const [28.0, 48.0, 80.0, 120.0])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () {
                                  _pushHistory();
                                  setState(
                                      () => editStyle.fontSize = presetSz);
                                },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: (editStyle.fontSize - presetSz).abs() < 1
                                  ? const Color(0xFF06B6D4).withAlpha(45)
                                  : StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: (editStyle.fontSize - presetSz).abs() < 1
                                    ? const Color(0xFF06B6D4)
                                    : StudioTheme.current.border,
                              ),
                            ),
                            child: Text(
                              '${presetSz.round()}',
                              style: const TextStyle(
                                fontSize: 11.0,
                                fontFamily: 'Consolas',
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: 'Type exact Font Size (8 to 300 px)',
                      child: InkWell(
                        onTap: _isAnyBusy
                            ? null
                            : () async {
                                final ctrl = TextEditingController(
                                    text: '${editStyle.fontSize.round()}');
                                final res = await showDialog<double?>(
                                  context: context,
                                  builder: (ctx) => AlertDialog(
                                    backgroundColor: StudioTheme.current.bgPanel,
                                    title: Text('$activeTrackId Font Size (px)',
                                        style: const TextStyle(fontSize: 13)),
                                    content: TextField(
                                      controller: ctrl,
                                      autofocus: true,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Size (8 - 300 px)',
                                      ),
                                      onSubmitted: (v) => Navigator.pop(
                                          ctx, double.tryParse(v.trim())),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(ctx, null),
                                        child: const Text('Cancel'),
                                      ),
                                      ElevatedButton(
                                        onPressed: () => Navigator.pop(ctx,
                                            double.tryParse(ctrl.text.trim())),
                                        child: const Text('Apply'),
                                      ),
                                    ],
                                  ),
                                );
                                ctrl.dispose();
                                if (res != null && mounted) {
                                  _pushHistory();
                                  setState(() => editStyle.fontSize =
                                      res.clamp(8.0, 300.0).toDouble());
                                }
                              },
                        borderRadius: BorderRadius.circular(4),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: StudioTheme.current.accent.withAlpha(32),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Edit',
                            style: TextStyle(
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              color: StudioTheme.current.accentSoft,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: editStyle.fontSize.clamp(10.0, 160.0),
                  min: 10,
                  max: 160,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: _isAnyBusy
                      ? null
                      : (v) {
                          setState(() => editStyle.fontSize = v);
                          _markHistoryDirty();
                        },
                ),
                // Free 2D X-Pos & Y-Pos Sliders (-50% to +150% — Edges & Off-Screen + Drag on Preview!)
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$activeTrackId X-Pos: ${(editStyle.xPosition * 100).round()}%',
                            style: const TextStyle(fontSize: 11.0),
                          ),
                          Slider(
                            value: editStyle.xPosition.clamp(-0.50, 1.50),
                            min: -0.50,
                            max: 1.50,
                            activeColor: const Color(0xFF06B6D4),
                            onChanged: _isAnyBusy
                                ? null
                                : (v) {
                                    setState(() => editStyle.xPosition = v);
                                    _markHistoryDirty();
                                  },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$activeTrackId Y-Pos: ${(editStyle.yPosition * 100).round()}%',
                            style: const TextStyle(fontSize: 11.0),
                          ),
                          Slider(
                            value: editStyle.yPosition.clamp(-0.50, 1.50),
                            min: -0.50,
                            max: 1.50,
                            activeColor: trackAccent,
                            onChanged: _isAnyBusy
                                ? null
                                : (v) {
                                    setState(() => editStyle.yPosition = v);
                                    _markHistoryDirty();
                                  },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Drag on preview or snap:',
                      style: TextStyle(fontSize: 11.0, color: Colors.white54),
                    ),
                    const Spacer(),
                    for (final snap in const [
                      (label: 'Left', x: 0.16, y: null),
                      (label: 'Center', x: 0.50, y: null),
                      (label: 'Right', x: 0.84, y: null),
                      (label: 'Top', x: null, y: 0.12),
                      (label: 'Mid', x: null, y: 0.50),
                      (label: 'Bot', x: null, y: 0.86),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(left: 3),
                        child: InkWell(
                          onTap: _isAnyBusy
                              ? null
                              : () {
                                  _pushHistory();
                                  setState(() {
                                    if (snap.x != null) {
                                      editStyle.xPosition = snap.x!;
                                    }
                                    if (snap.y != null) {
                                      editStyle.yPosition = snap.y!;
                                    }
                                  });
                                },
                          borderRadius: BorderRadius.circular(4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 2),
                            decoration: BoxDecoration(
                              color: StudioTheme.current.bgInput,
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                  color: StudioTheme.current.border),
                            ),
                            child: Text(
                              snap.label,
                              style: const TextStyle(
                                  fontSize: 11.0, color: Colors.white70),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 5),
                if (editCaps.isNotEmpty) ...[
                  _buildCaptionFindReplacePanel(
                    activeTrackId: activeTrackId,
                    editStyle: editStyle,
                    trackAccent: trackAccent,
                    totalBlocks: editCaps.length,
                  ),
                  const SizedBox(height: 4),
                  // 1-Click Split @ Playhead & Merge Next Quick Action Strip
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message:
                              'Split caption at current Playhead (${_currentSec.toStringAsFixed(2)}s) — or at midpoint if Playhead is outside',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _splitCaptionAtPlayhead(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFF59E0B).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.content_cut_rounded,
                                      size: 11.5, color: Color(0xFFFBBF24)),
                                  SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Split @ Playhead',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.0,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFFDE68A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Tooltip(
                          message:
                              'Merge selected (or active) caption block with the next caption block',
                          child: InkWell(
                            onTap: (_isAnyBusy || editCaps.length < 2)
                                ? null
                                : () => _mergeCaptionWithNext(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 4),
                              decoration: BoxDecoration(
                                color: editCaps.length >= 2
                                    ? const Color(0xFF10B981).withAlpha(24)
                                    : StudioTheme.current.bgInput,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: editCaps.length >= 2
                                      ? const Color(0xFF10B981).withAlpha(115)
                                      : StudioTheme.current.border,
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.merge_type_rounded,
                                    size: 12.5,
                                    color: editCaps.length >= 2
                                        ? const Color(0xFF34D399)
                                        : Colors.white24,
                                  ),
                                  const SizedBox(width: 3.5),
                                  Flexible(
                                    child: Text(
                                      'Merge Next',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.0,
                                        fontWeight: FontWeight.bold,
                                        color: editCaps.length >= 2
                                            ? const Color(0xFFA7F3D0)
                                            : Colors.white24,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  // 1-Click Auto-Cleanup: Fix Overlaps & Tiny Gaps (Live Diagnostics Badge!)
                  () {
                    final diag = _analyzeActiveCleanupScope();
                    final hasIssues = diag.total > 0;
                    final hasOverlaps = diag.overlaps > 0;
                    final accentCol = hasOverlaps
                        ? const Color(0xFFF43F5E)
                        : (hasIssues
                            ? const Color(0xFF06B6D4)
                            : const Color(0xFF22C55E));
                    final summaryParts = <String>[
                      if (diag.overlaps > 0) '${diag.overlaps} overlap',
                      if (diag.tinyGaps > 0) '${diag.tinyGaps} gap',
                      if (diag.badBlocks > 0) '${diag.badBlocks} fix',
                    ];
                    final badgeText = hasIssues
                        ? summaryParts.join(' • ')
                        : 'Clean ✓';
                    return Row(
                      children: [
                        Expanded(
                          child: Tooltip(
                            message:
                                'Auto-fix colliding overlaps, close tiny flicker gaps (<=0.30s), sort out-of-order timestamps & remove empty blocks',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : _autoCleanupCaptionOverlapsAndGaps,
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 4.5),
                                decoration: BoxDecoration(
                                  color: accentCol.withAlpha(hasIssues ? 28 : 16),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color:
                                        accentCol.withAlpha(hasIssues ? 135 : 80),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      hasIssues
                                          ? Icons.auto_fix_high_rounded
                                          : Icons.verified_rounded,
                                      size: 12,
                                      color: accentCol,
                                    ),
                                    const SizedBox(width: 4.5),
                                    Expanded(
                                      child: Text(
                                        'Fix Overlaps & Gaps',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.0,
                                          fontWeight: FontWeight.bold,
                                          color: hasIssues
                                              ? Colors.white
                                              : const Color(0xFF86EFAC),
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: accentCol.withAlpha(42),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        badgeText,
                                        style: TextStyle(
                                          fontSize: 11.0,
                                          fontWeight: FontWeight.bold,
                                          fontFamily: 'Consolas',
                                          color: hasOverlaps
                                              ? const Color(0xFFFDA4AF)
                                              : (hasIssues
                                                  ? const Color(0xFF67E8F9)
                                                  : const Color(0xFF4ADE80)),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (_extraCaptionTracks.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Tooltip(
                            message:
                                'Clean all caption tracks (C1 + ${_extraCaptionTracks.map((t) => t.id).join("+")}) together in 1 click',
                            child: InkWell(
                              onTap: _isAnyBusy
                                  ? null
                                  : () => setState(() => _capCleanupAllTracks =
                                      !_capCleanupAllTracks),
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6.5, vertical: 5),
                                decoration: BoxDecoration(
                                  color: _capCleanupAllTracks
                                      ? const Color(0xFF06B6D4).withAlpha(42)
                                      : StudioTheme.current.bgInput,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: _capCleanupAllTracks
                                        ? const Color(0xFF06B6D4)
                                        : StudioTheme.current.border,
                                  ),
                                ),
                                child: Text(
                                  'All',
                                  style: TextStyle(
                                    fontSize: 11.0,
                                    fontWeight: _capCleanupAllTracks
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: _capCleanupAllTracks
                                        ? Colors.white
                                        : Colors.white60,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    );
                  }(),
                  const SizedBox(height: 5),
                  () {
                    final searchRx = _showCaptionFindReplace
                        ? _buildCaptionSearchRegex(_capFindController.text)
                        : null;
                    final indexedCaps = <({int num, CaptionItem cap, int hits})>[];
                    for (int i = 0; i < editCaps.length; i++) {
                      final c = editCaps[i];
                      final hits = searchRx != null
                          ? searchRx.allMatches(c.text).length
                          : 0;
                      if (_capFindFilterOnlyMatches &&
                          searchRx != null &&
                          hits == 0) {
                        continue;
                      }
                      indexedCaps.add((num: i + 1, cap: c, hits: hits));
                    }
                    return Container(
                      height: 155,
                      padding: const EdgeInsets.all(5),
                      decoration: BoxDecoration(
                        color: StudioTheme.current.bgInput,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: Colors.white.withAlpha(16)),
                      ),
                      child: indexedCaps.isEmpty
                          ? const Center(
                              child: Text(
                                'No matching caption blocks',
                                style: TextStyle(
                                    fontSize: 11.5, color: Colors.white38),
                              ),
                            )
                          : ListView.builder(
                              itemCount: indexedCaps.length,
                              itemBuilder: (ctx, idx) {
                                final entry = indexedCaps[idx];
                                final cap = entry.cap;
                                final isSel = cap.id == _selectedCaptionId;
                                final isMatch = entry.hits > 0;
                                final hasOverlapNext =
                                    entry.num < editCaps.length &&
                                        (editCaps[entry.num].startSec -
                                                cap.endSec) <
                                            -0.005;
                                return GestureDetector(
                                  onTap: () {
                                    _selectCaption(cap,
                                        trackId: activeTrackId);
                                    _seekToSeconds(cap.startSec + 0.05);
                                  },
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 5),
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: isSel
                                          ? trackAccent.withAlpha(24)
                                          : (isMatch
                                              ? const Color(0xFF22C55E)
                                                  .withAlpha(20)
                                              : StudioTheme.current.bgPanel),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: isSel
                                            ? trackAccent
                                            : (isMatch
                                                ? const Color(0xFF22C55E)
                                                    .withAlpha(135)
                                                : Colors.white.withAlpha(12)),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '$activeTrackId #${entry.num}  ${cap.timecode}',
                                                style: const TextStyle(
                                                    fontSize: 11.0,
                                                    fontFamily: 'Consolas',
                                                    color: Colors.white54),
                                              ),
                                            ),
                                            if (hasOverlapNext)
                                              Tooltip(
                                                message:
                                                    'Overlaps with #${entry.num + 1} — click "Fix Overlaps & Gaps" above',
                                                child: Container(
                                                  margin: const EdgeInsets.only(
                                                      right: 4),
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 4,
                                                      vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF43F5E)
                                                        .withAlpha(46),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                    border: Border.all(
                                                      color: const Color(
                                                              0xFFF43F5E)
                                                          .withAlpha(150),
                                                      width: 0.7,
                                                    ),
                                                  ),
                                                  child: const Text(
                                                    'OVERLAP',
                                                    style: TextStyle(
                                                      fontSize: 11.0,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      color: Color(0xFFFDA4AF),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            if (isMatch)
                                              Container(
                                                margin: const EdgeInsets.only(
                                                    right: 4),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                        horizontal: 4.5,
                                                        vertical: 1),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF22C55E)
                                                      .withAlpha(42),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${entry.hits}x',
                                                  style: const TextStyle(
                                                    fontSize: 11.0,
                                                    fontWeight: FontWeight.bold,
                                                    color: Color(0xFF4ADE80),
                                                  ),
                                                ),
                                              ),
                                            Tooltip(
                                              message:
                                                  'Split #${entry.num} (at Playhead if inside, else Midpoint)',
                                              child: InkWell(
                                                onTap: _isAnyBusy
                                                    ? null
                                                    : () =>
                                                        _splitCaptionAtPlayhead(
                                                            targetCap: cap),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 4,
                                                      vertical: 1.5),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFF59E0B)
                                                        .withAlpha(24),
                                                    borderRadius:
                                                        BorderRadius.circular(4),
                                                  ),
                                                  child: const Icon(
                                                    Icons.content_cut_rounded,
                                                    size: 11,
                                                    color: Color(0xFFFBBF24),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (entry.num < editCaps.length) ...[
                                              const SizedBox(width: 3),
                                              Tooltip(
                                                message:
                                                    'Merge #${entry.num} with #${entry.num + 1}',
                                                child: InkWell(
                                                  onTap: _isAnyBusy
                                                      ? null
                                                      : () =>
                                                          _mergeCaptionWithNext(
                                                              targetCap: cap),
                                                  borderRadius:
                                                      BorderRadius.circular(4),
                                                  child: Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 4,
                                                        vertical: 1.5),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                              0xFF10B981)
                                                          .withAlpha(24),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                    ),
                                                    child: const Icon(
                                                      Icons.merge_type_rounded,
                                                      size: 11.5,
                                                      color: Color(0xFF34D399),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(width: 3),
                                            Tooltip(
                                              message: 'Delete #${entry.num}',
                                              child: InkWell(
                                                onTap: _isAnyBusy
                                                    ? null
                                                    : () => _deleteCaption(cap,
                                                        trackId: activeTrackId),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                                child: const Padding(
                                                  padding: EdgeInsets.all(1.5),
                                                  child: Icon(
                                                    Icons.close_rounded,
                                                    size: 11.5,
                                                    color: Colors.white38,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 3),
                                        TextFormField(
                                          key: ValueKey(
                                              'list_cap_${activeTrackId}_${cap.id}_$_captionListRev'),
                                          initialValue: cap.text,
                                          maxLines: null,
                                          textDirection: editStyle.isRtl
                                              ? TextDirection.rtl
                                              : TextDirection.ltr,
                                          style:
                                              const TextStyle(fontSize: 11.5),
                                          onChanged: (val) {
                                            setState(() => cap.text = val);
                                            _markHistoryDirty();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    );
                  }(),
                  const SizedBox(height: 6),
                  // 1-Click Export (.SRT / .VTT / .TXT) & Copy Transcript Bar
                  Row(
                    children: [
                      Expanded(
                        child: Tooltip(
                          message: 'Save $activeTrackId Subtitles as .SRT',
                          child: InkWell(
                            onTap: _isAnyBusy ? null : _handleSaveC1ToSrt,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: StudioTheme.current.bgInput,
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                    color: StudioTheme.current.border),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.save_rounded,
                                      size: 11.5, color: Color(0xFFFACC15)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.SRT',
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
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              'Export $activeTrackId Subtitles as WebVTT (.VTT) for YouTube / Web',
                          child: InkWell(
                            onTap: _isAnyBusy ? null : _handleSaveCaptionsToVtt,
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFF06B6D4).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFF06B6D4).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.subtitles_rounded,
                                      size: 11.5, color: Color(0xFF22D3EE)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.VTT',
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
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              'Export $activeTrackId Clean Transcript as .TXT (no timestamps)',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _handleSaveCaptionsToTxt(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFA855F7).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: const Color(0xFFA855F7).withAlpha(115),
                                ),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.description_rounded,
                                      size: 11.5, color: Color(0xFFD8B4FE)),
                                  SizedBox(width: 3),
                                  Text(
                                    '.TXT',
                                    style: TextStyle(
                                      fontSize: 11.0,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFFE9D5FF),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message:
                              '1-Click Copy $activeTrackId Clean Transcript to Clipboard',
                          child: InkWell(
                            onTap: _isAnyBusy
                                ? null
                                : () => _handleCopyCaptionsTranscript(),
                            borderRadius: BorderRadius.circular(5),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 5, vertical: 5),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _copiedTranscriptJustNow
                                    ? const Color(0xFF22C55E).withAlpha(42)
                                    : const Color(0xFF10B981).withAlpha(24),
                                borderRadius: BorderRadius.circular(5),
                                border: Border.all(
                                  color: _copiedTranscriptJustNow
                                      ? const Color(0xFF22C55E)
                                      : const Color(0xFF10B981).withAlpha(115),
                                ),
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    _copiedTranscriptJustNow
                                        ? Icons.check_rounded
                                        : Icons.copy_rounded,
                                    size: 11.5,
                                    color: _copiedTranscriptJustNow
                                        ? const Color(0xFF4ADE80)
                                        : const Color(0xFF34D399),
                                  ),
                                  const SizedBox(width: 3),
                                  Flexible(
                                    child: Text(
                                      _copiedTranscriptJustNow
                                          ? 'Copied'
                                          : 'Copy',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.0,
                                        fontWeight: FontWeight.bold,
                                        color: _copiedTranscriptJustNow
                                            ? const Color(0xFF86EFAC)
                                            : const Color(0xFFA7F3D0),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      PopupMenuButton<String>(
                        enabled: !_isAnyBusy,
                        tooltip:
                            'More Export & Copy Options (Timestamped TXT, Save As SRT, Export All Tracks)',
                        color: StudioTheme.current.bgPanel,
                        padding: EdgeInsets.zero,
                        onSelected: (action) {
                          switch (action) {
                            case 'srt_as':
                              _handleSaveC1ToSrt(forceSaveAs: true);
                              break;
                            case 'txt_ts':
                              _handleSaveCaptionsToTxt(includeTimestamps: true);
                              break;
                            case 'copy_ts':
                              _handleCopyCaptionsTranscript(
                                  includeTimestamps: true);
                              break;
                            case 'copy_vtt':
                              _handleCopyCaptionsTranscript(asWebVtt: true);
                              break;
                            case 'bundle_all':
                              _handleExportAllCaptionTracksBundle();
                              break;
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'txt_ts',
                            child: Row(children: [
                              const Icon(Icons.schedule_rounded,
                                  size: 14, color: Color(0xFFD8B4FE)),
                              const SizedBox(width: 7),
                              Text('Save $activeTrackId Timestamped .TXT',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'copy_ts',
                            child: Row(children: [
                              const Icon(Icons.content_copy_rounded,
                                  size: 14, color: Color(0xFF34D399)),
                              const SizedBox(width: 7),
                              Text('Copy $activeTrackId with Timestamps',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'copy_vtt',
                            child: Row(children: [
                              const Icon(Icons.subtitles_rounded,
                                  size: 14, color: Color(0xFF22D3EE)),
                              const SizedBox(width: 7),
                              Text('Copy $activeTrackId WebVTT Text',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          PopupMenuItem(
                            value: 'srt_as',
                            child: Row(children: [
                              const Icon(Icons.save_as_rounded,
                                  size: 14, color: Color(0xFFFACC15)),
                              const SizedBox(width: 7),
                              Text('Save $activeTrackId .SRT As...',
                                  style: const TextStyle(fontSize: 11)),
                            ]),
                          ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: 'bundle_all',
                            child: Row(children: [
                              const Icon(Icons.folder_zip_rounded,
                                  size: 14, color: Colors.amberAccent),
                              const SizedBox(width: 7),
                              Text(
                                _extraCaptionTracks.isEmpty
                                    ? 'Export Bundle (.SRT + .VTT + .TXT)'
                                    : 'Export All Tracks (.SRT + .VTT + .TXT)',
                                style: const TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold),
                              ),
                            ]),
                          ),
                        ],
                        child: Container(
                          width: 26,
                          height: 25,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: StudioTheme.current.bgInput,
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                                color: StudioTheme.current.border),
                          ),
                          child: const Icon(Icons.more_vert_rounded,
                              size: 13.5, color: Colors.white70),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.amberAccent,
                      side: BorderSide(
                          color: Colors.amberAccent.withAlpha(110)),
                    ),
                    onPressed: (_isAnyBusy || !hasVideos)
                        ? null
                        : _handleDirectBurnC1Captions,
                    icon: const Icon(Icons.local_fire_department_rounded,
                        size: 13),
                    label: Text(_extraCaptionTracks.isEmpty
                        ? 'Burn C1 Captions Into Video'
                        : 'Burn All Captions Into Video'),
                  ),
                ],
              ],
            ),
            accent: trackAccent,
          );
        }(),
        _buildYouTubeChaptersCard(),
        _buildToolCard(
          'Motion Text (276+) & News Ticker (پٹی)',
          TextMotionBrowserPanel(
            isProcessing: _isAnyBusy,
            hasSelectedTextLayer: isEditingTextLayer,
            selectedAnimId: isEditingTextLayer
                ? _layerStyles[selLayer.id]?.textAnimId
                : null,
            onPickPreset: (preset, {required applyToSelected}) {
              _applyOrAddMotionTextPreset(
                preset,
                applyToSelected: applyToSelected,
              );
            },
            onAddQuickTicker: ({
              required text,
              required badge,
              required direction,
              required position,
              required speed,
              required presetId,
            }) {
              final pr = TextMotionLibrary.byId(presetId) ??
                  TextMotionLibrary.byId('tk_urdu_breaking')!;
              _applyOrAddMotionTextPreset(
                pr,
                applyToSelected: false,
                textOverride: text,
                badgeOverride: badge,
                directionOverride: direction,
                positionOverride: position,
                speedOverride: speed,
              );
            },
          ),
          accent: const Color(0xFFA855F7),
        ),
        _buildToolCard(
          'Motion Graphics Templates Studio (40+)',
          MotionTextTemplatesPanel(
            isProcessing: _isAnyBusy,
            onAddToTimeline: (template, {required durationSec}) {
              _applyOrAddMotionTextTemplate(
                template,
                durationSec: durationSec,
              );
            },
          ),
          accent: const Color(0xFF8B5CF6),
        ),
        _buildToolCard(
          isEditingTextLayer
              ? 'Edit Text (${selLayer.name})'
              : 'Add Text Layer',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('title'),
                      child: const Text('+ Title'),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('subtitle'),
                      child: const Text('+ Sub'),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _isProcessing
                          ? null
                          : () => _addPresetTextLayer('body'),
                      child: const Text('+ Body'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _textController,
                maxLines: 2,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(labelText: 'Text Content'),
                onChanged: (v) {
                  setState(() {
                    if (isEditingTextLayer) {
                      selLayer.content = v;
                      selLayer.name = v.isEmpty ? 'Text' : v;
                      _propTextController.text = v;
                    }
                  });
                  if (isEditingTextLayer) _markHistoryDirty();
                },
              ),
              const SizedBox(height: 6),
              _buildFontSelector(),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: StudioColorSwatchButton(
                      label: 'Color',
                      color: ColorUtils.parseColor(_textColor),
                      enabled: !_isProcessing,
                      onColorPicked: (c) {
                        if (isEditingTextLayer) _pushHistory();
                        setState(() {
                          _textColor = ColorUtils.toHex(c);
                          if (isEditingTextLayer) selLayer.color = _textColor;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Size: ${_textSize.round()}px',
                            style: const TextStyle(fontSize: 11.0)),
                        Slider(
                          value: _textSize,
                          min: 18,
                          max: 120,
                          activeColor: const Color(0xFF06B6D4),
                          onChanged: _isProcessing
                              ? null
                              : (v) {
                                  setState(() {
                                    _textSize = v;
                                    if (isEditingTextLayer) {
                                      selLayer.size = v.round();
                                    }
                                  });
                                  if (isEditingTextLayer) _markHistoryDirty();
                                },
                        ),
                      ],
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

}
