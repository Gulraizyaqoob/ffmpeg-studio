import 'package:flutter/material.dart';

import '../services/news_article_highlight_service.dart';

class NewsArticleHighlightCard extends StatefulWidget {
  final bool isProcessing;
  final String projectAspectRatio; // 'auto' | '16:9' | '9:16' | '1:1'
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String videoPath, {required bool asOverlayV2})
      onVideoReady;

  const NewsArticleHighlightCard({
    super.key,
    required this.isProcessing,
    required this.projectAspectRatio,
    required this.onStatusUpdate,
    required this.onVideoReady,
  });

  @override
  State<NewsArticleHighlightCard> createState() =>
      _NewsArticleHighlightCardState();
}

class _NewsArticleHighlightCardState extends State<NewsArticleHighlightCard>
    with SingleTickerProviderStateMixin {
  final _urlCtrl = TextEditingController();
  final _sourceCtrl = TextEditingController(text: 'DAWN NEWS');
  final _badgeCtrl = TextEditingController(text: 'BREAKING NEWS');
  final _dateCtrl = TextEditingController();
  final _headlineCtrl = TextEditingController(
    text: 'Imran Khan Is Arrested Outside Islamabad High Court',
  );
  final _bodyCtrl = TextEditingController(
    text:
        'ISLAMABAD — In a dramatic turn of events on Tuesday afternoon, former Prime Minister Imran Khan was taken into custody outside the Islamabad High Court premises amid heightened security. Officials confirmed the arrest following a warrant issued earlier this week, sparking immediate reactions across the country.',
  );
  final _highlightCtrl = TextEditingController(
    text: 'Imran Khan Is Arrested',
  );

  String _theme = 'classic_newspaper';
  String _highlightHex = '#FACC15';
  String _cameraStyle = 'cinematic_3d_zoom';
  String _ratioMode = 'auto';
  double _durationSec = 5.0;
  int _fps = 30;
  bool _dimUnselected = true;
  bool _includeSfx = true;
  bool _fetchingUrl = false;
  bool _localBusy = false;
  String? _fetchError;

  late final AnimationController _previewCtrl;

  @override
  void initState() {
    super.initState();
    _previewCtrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: (_durationSec * 1000).round()),
    )..value = 0.72;
  }

  @override
  void dispose() {
    _previewCtrl.dispose();
    _urlCtrl.dispose();
    _sourceCtrl.dispose();
    _badgeCtrl.dispose();
    _dateCtrl.dispose();
    _headlineCtrl.dispose();
    _bodyCtrl.dispose();
    _highlightCtrl.dispose();
    super.dispose();
  }

  String get _effectiveAspectRatio {
    if (_ratioMode != 'auto') return _ratioMode;
    if (widget.projectAspectRatio == '9:16') return '9:16';
    if (widget.projectAspectRatio == '1:1') return '1:1';
    return '16:9';
  }

  NewsArticleHighlightConfig _buildConfig() {
    final rawHl = _highlightCtrl.text.trim();
    final phrases = rawHl
        .split(RegExp(r'[\n|]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    return NewsArticleHighlightConfig(
      sourceName: _sourceCtrl.text.trim(),
      categoryBadge: _badgeCtrl.text.trim(),
      dateText: _dateCtrl.text.trim(),
      headline: _headlineCtrl.text.trim(),
      bodyText: _bodyCtrl.text.trim(),
      highlightPhrases: phrases.isEmpty ? [_headlineCtrl.text.trim()] : phrases,
      theme: _theme,
      highlightColorHex: _highlightHex,
      cameraStyle: _cameraStyle,
      dimUnselected: _dimUnselected,
      includeMarkerSfx: _includeSfx,
      aspectRatio: _effectiveAspectRatio,
      durationSec: _durationSec,
      fps: _fps,
    );
  }

  void _replayPreview() {
    _previewCtrl.duration =
        Duration(milliseconds: (_durationSec * 1000).round());
    _previewCtrl.forward(from: 0.0);
  }

  Future<void> _handleFetchUrl() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || _fetchingUrl) return;
    setState(() {
      _fetchingUrl = true;
      _fetchError = null;
    });
    try {
      final article = await NewsArticleHighlightService.fetchArticleFromUrl(url);
      if (!mounted) return;
      setState(() {
        _sourceCtrl.text = article.sourceName;
        _headlineCtrl.text = article.headline;
        _bodyCtrl.text = article.bodyText;
        if (article.dateText.isNotEmpty) {
          _dateCtrl.text = article.dateText;
        }
        _highlightCtrl.text = article.headline;
        if (RegExp(r'[\u0600-\u06FF]').hasMatch(article.headline)) {
          _theme = 'urdu_akhbar';
        }
      });
      _replayPreview();
    } catch (e) {
      if (mounted) {
        setState(() => _fetchError = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _fetchingUrl = false);
    }
  }

  Future<void> _handleRender({required bool asOverlayV2}) async {
    if (widget.isProcessing || _localBusy) return;
    final cfg = _buildConfig();
    if (cfg.headline.isEmpty && cfg.bodyText.isEmpty) {
      setState(() => _fetchError = 'Enter a headline or article text first.');
      return;
    }

    setState(() {
      _localBusy = true;
      _fetchError = null;
    });
    widget.onStatusUpdate(true, 'Rendering News Article Highlight...', 0.04);

    try {
      final path = await NewsArticleHighlightService.renderVideo(
        config: cfg,
        onProgress: (msg, prog) {
          if (mounted) {
            widget.onStatusUpdate(true, msg, prog);
          }
        },
      );
      if (!mounted) return;
      await widget.onVideoReady(path, asOverlayV2: asOverlayV2);
      widget.onStatusUpdate(
        false,
        'Added News Article Highlight to ${asOverlayV2 ? "V2 Overlay" : "V1 Timeline"}!',
        1.0,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _fetchError = e.toString().replaceFirst('Exception: ', ''));
        widget.onStatusUpdate(false, 'News Highlight Error: $e', 0.0);
      }
    } finally {
      if (mounted) setState(() => _localBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.isProcessing || _localBusy;
    final cfg = _buildConfig();
    final previewRatio = _effectiveAspectRatio == '9:16'
        ? 9 / 16
        : (_effectiveAspectRatio == '1:1' ? 1.0 : 16 / 9);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Paste a news URL or type any headline/article — auto-renders a documentary newspaper highlight clip with marker sweep & 3D zoom (English + Urdu RTL).',
          style: TextStyle(fontSize: 10.5, color: Colors.white60, height: 1.3),
        ),
        const SizedBox(height: 8),

        // Live Animated Preview Box
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF09090B),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.white.withAlpha(24)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            alignment: Alignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 165),
                child: AspectRatio(
                  aspectRatio: previewRatio,
                  child: AnimatedBuilder(
                    animation: _previewCtrl,
                    builder: (_, __) => CustomPaint(
                      painter: NewsArticleHighlightPainter(
                        config: cfg,
                        progress: _previewCtrl.value,
                      ),
                      size: Size.infinite,
                    ),
                  ),
                ),
              ),
              Positioned(
                right: 6,
                bottom: 6,
                child: Material(
                  color: Colors.black.withAlpha(175),
                  borderRadius: BorderRadius.circular(16),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _replayPreview,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_arrow_rounded,
                              size: 14, color: Color(0xFFFACC15)),
                          SizedBox(width: 3),
                          Text(
                            'Preview',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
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
        ),
        const SizedBox(height: 8),

        // URL Auto-Fetch Row
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _urlCtrl,
                enabled: !busy && !_fetchingUrl,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: 'Paste news article URL (optional)...',
                  prefixIcon: Icon(Icons.link_rounded, size: 15),
                ),
                onSubmitted: (_) => _handleFetchUrl(),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              height: 32,
              child: ElevatedButton.icon(
                onPressed: (busy || _fetchingUrl) ? null : _handleFetchUrl,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1E293B),
                  foregroundColor: const Color(0xFFFACC15),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: _fetchingUrl
                    ? const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.8),
                      )
                    : const Icon(Icons.download_rounded, size: 14),
                label: const Text('Fetch', style: TextStyle(fontSize: 11)),
              ),
            ),
          ],
        ),

        if (_fetchError != null) ...[
          const SizedBox(height: 5),
          Text(
            _fetchError!,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFFFCA5A5)),
          ),
        ],
        const SizedBox(height: 8),

        // Source + Badge + Date row
        Row(
          children: [
            Expanded(
              flex: 5,
              child: TextField(
                controller: _sourceCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Newspaper / Site',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 4,
              child: TextField(
                controller: _badgeCtrl,
                enabled: !busy,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Badge',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Headline
        TextField(
          controller: _headlineCtrl,
          enabled: !busy,
          maxLines: 2,
          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Headline',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),

        // Article Body
        TextField(
          controller: _bodyCtrl,
          enabled: !busy,
          maxLines: 3,
          style: const TextStyle(fontSize: 11),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Article Text / Paragraph',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),

        // Highlight Line(s)
        TextField(
          controller: _highlightCtrl,
          enabled: !busy,
          maxLines: 2,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFFFDE047),
          ),
          decoration: InputDecoration(
            isDense: true,
            labelText: 'Line(s) to Highlight (use | for multiple)',
            suffixIcon: Tooltip(
              message: 'Use full headline as highlight',
              child: IconButton(
                icon: const Icon(Icons.auto_fix_high_rounded, size: 15),
                onPressed: busy
                    ? null
                    : () {
                        setState(() {
                          _highlightCtrl.text = _headlineCtrl.text.trim();
                        });
                        _replayPreview();
                      },
              ),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),

        // Theme Presets
        const Text(
          'Paper / Website Style',
          style: TextStyle(
              fontSize: 10, fontWeight: FontWeight.w700, color: Colors.white70),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final t in NewsArticleHighlightService.themes)
              ChoiceChip(
                label: Text(t.label, style: const TextStyle(fontSize: 10)),
                selected: _theme == t.id,
                visualDensity: VisualDensity.compact,
                selectedColor: const Color(0xFFFACC15).withAlpha(55),
                onSelected: busy
                    ? null
                    : (_) {
                        setState(() => _theme = t.id);
                        _replayPreview();
                      },
              ),
          ],
        ),
        const SizedBox(height: 8),

        // Marker Color + Camera Style row
        Row(
          children: [
            const Text(
              'Marker:',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: Colors.white70),
            ),
            const SizedBox(width: 6),
            for (final c in NewsArticleHighlightService.highlightColors)
              Padding(
                padding: const EdgeInsets.only(right: 5),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: busy
                      ? null
                      : () {
                          setState(() => _highlightHex = c.hex);
                          _replayPreview();
                        },
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: NewsArticleHighlightConfig.parseHexColor(c.hex),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: _highlightHex == c.hex
                            ? Colors.white
                            : Colors.white24,
                        width: _highlightHex == c.hex ? 2.2 : 1.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),

        // Camera Motion
        Wrap(
          spacing: 5,
          runSpacing: 5,
          children: [
            for (final cam in NewsArticleHighlightService.cameraStyles)
              ChoiceChip(
                label: Text(cam.label, style: const TextStyle(fontSize: 10)),
                selected: _cameraStyle == cam.id,
                visualDensity: VisualDensity.compact,
                selectedColor: const Color(0xFF38BDF8).withAlpha(55),
                onSelected: busy
                    ? null
                    : (_) {
                        setState(() => _cameraStyle = cam.id);
                        _replayPreview();
                      },
              ),
          ],
        ),
        const SizedBox(height: 6),

        // Duration + Aspect + FPS
        Row(
          children: [
            Text(
              'Duration: ${_durationSec.toStringAsFixed(1)}s',
              style: const TextStyle(fontSize: 10.5, color: Colors.white70),
            ),
            Expanded(
              child: Slider(
                value: _durationSec,
                min: 3.0,
                max: 10.0,
                divisions: 14,
                activeColor: const Color(0xFFFACC15),
                onChanged: busy
                    ? null
                    : (v) => setState(() => _durationSec = v),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _ratioMode,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Ratio',
                ),
                style: const TextStyle(fontSize: 11, color: Colors.white),
                items: const [
                  DropdownMenuItem(value: 'auto', child: Text('Auto')),
                  DropdownMenuItem(value: '16:9', child: Text('16:9 HD')),
                  DropdownMenuItem(value: '9:16', child: Text('9:16 Reel')),
                  DropdownMenuItem(value: '1:1', child: Text('1:1 Square')),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _ratioMode = v);
                      },
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _fps,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'FPS',
                ),
                style: const TextStyle(fontSize: 11, color: Colors.white),
                items: const [
                  DropdownMenuItem(value: 24, child: Text('24 fps')),
                  DropdownMenuItem(value: 30, child: Text('30 fps')),
                  DropdownMenuItem(value: 60, child: Text('60 fps')),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        if (v != null) setState(() => _fps = v);
                      },
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Toggles: Dim Focus & Marker SFX
        Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Focus Dim', style: TextStyle(fontSize: 10.5)),
                value: _dimUnselected,
                activeColor: const Color(0xFFFACC15),
                onChanged: busy
                    ? null
                    : (v) => setState(() => _dimUnselected = v ?? true),
              ),
            ),
            Expanded(
              child: CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Marker SFX', style: TextStyle(fontSize: 10.5)),
                value: _includeSfx,
                activeColor: const Color(0xFFFACC15),
                onChanged: busy
                    ? null
                    : (v) => setState(() => _includeSfx = v ?? true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Render & Add Buttons
        Row(
          children: [
            Expanded(
              flex: 3,
              child: ElevatedButton.icon(
                onPressed: busy ? null : () => _handleRender(asOverlayV2: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFACC15),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.layers_rounded, size: 15),
                label: const Text(
                  'Add to V2 Overlay',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed:
                    busy ? null : () => _handleRender(asOverlayV2: false),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFFACC15),
                  side: const BorderSide(color: Color(0xFFFACC15)),
                ),
                icon: const Icon(Icons.movie_rounded, size: 14),
                label: const Text(
                  'Add V1',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
