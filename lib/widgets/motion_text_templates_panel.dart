import 'package:flutter/material.dart';

import '../data/motion_text_presets.dart';
import '../models/keyframe_easing.dart';
import '../models/motion_text_template.dart';
import '../services/motion_text_template_store.dart';
import 'color_picker_dialog.dart';
import 'motion_text_renderer.dart';

class MotionTextTemplatesPanel extends StatefulWidget {
  final bool isProcessing;
  final void Function(
    MotionTextTemplate template, {
    required double durationSec,
  }) onAddToTimeline;

  const MotionTextTemplatesPanel({
    super.key,
    required this.isProcessing,
    required this.onAddToTimeline,
  });

  @override
  State<MotionTextTemplatesPanel> createState() =>
      _MotionTextTemplatesPanelState();
}

class _MotionTextTemplatesPanelState extends State<MotionTextTemplatesPanel>
    with SingleTickerProviderStateMixin {
  final _searchController = TextEditingController();
  final _nameController = TextEditingController();
  final _titleController = TextEditingController();
  final _subtitleController = TextEditingController();
  final _badgeController = TextEditingController();
  final _durationController = TextEditingController(text: '5');
  final _previewScroll = ScrollController();
  late final AnimationController _inspectorController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();
  List<MotionTextTemplate> _customTemplates = const [];
  Set<String> _favorites = <String>{};
  MotionTextTemplate _editing = motionTextPresets.first;
  String _category = 'all';
  bool _favoritesOnly = false;
  bool _loading = true;
  double _previewWidth = 640;
  double _scrollOffset = 0;
  String? _storageError;

  @override
  void initState() {
    super.initState();
    _setControllers(_editing);
    _previewScroll.addListener(_onPreviewScroll);
    _loadSavedTemplates();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _nameController.dispose();
    _titleController.dispose();
    _subtitleController.dispose();
    _badgeController.dispose();
    _durationController.dispose();
    _previewScroll
      ..removeListener(_onPreviewScroll)
      ..dispose();
    _inspectorController.dispose();
    super.dispose();
  }

  Future<void> _loadSavedTemplates() async {
    try {
      final saved = await MotionTextTemplateStore.load();
      if (!mounted) return;
      setState(() {
        _customTemplates = saved.templates;
        _favorites = saved.favorites;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _storageError = error.toString();
        _loading = false;
      });
    }
  }

  void _onPreviewScroll() {
    if (!_previewScroll.hasClients) return;
    final offset = _previewScroll.offset;
    if ((offset - _scrollOffset).abs() > 100) {
      setState(() => _scrollOffset = offset);
    } else {
      _scrollOffset = offset;
    }
  }

  List<MotionTextTemplate> get _filteredTemplates {
    final query = _searchController.text.trim().toLowerCase();
    return <MotionTextTemplate>[
      ...motionTextPresets,
      ..._customTemplates,
    ].where((template) {
      if (_category != 'all' && template.category != _category) return false;
      if (_favoritesOnly && !_favorites.contains(template.id)) return false;
      return query.isEmpty ||
          template.name.toLowerCase().contains(query) ||
          template.category.toLowerCase().contains(query) ||
          template.text.toLowerCase().contains(query) ||
          template.subtitle.toLowerCase().contains(query) ||
          template.motion.toLowerCase().contains(query);
    }).toList();
  }

  void _setControllers(MotionTextTemplate template) {
    _nameController.text = template.name;
    _titleController.text = template.text;
    _subtitleController.text = template.subtitle;
    _badgeController.text = template.badge;
  }

  void _selectTemplate(MotionTextTemplate template) {
    setState(() {
      _editing = template;
      _setControllers(template);
    });
  }

  void _update(MotionTextTemplate template) {
    setState(() => _editing = template);
  }

  Future<void> _pickColor({
    required String label,
    required String current,
    required void Function(String hex) apply,
  }) async {
    final picked = await showStudioColorPickerDialog(
      context,
      initialColor: _color(current),
      title: label,
    );
    if (picked == null || !mounted) return;
    apply('#${(picked.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}');
  }

  Future<void> _toggleFavorite(String id) async {
    final next = Set<String>.from(_favorites);
    if (!next.add(id)) next.remove(id);
    setState(() => _favorites = next);
    await _persist();
  }

  Future<void> _saveCustomTemplate() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _storageError = 'Enter a name before saving this template.');
      return;
    }
    final custom = _editing.copyWith(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      category: 'custom',
    );
    setState(() {
      _customTemplates = [..._customTemplates, custom];
      _editing = custom;
      _storageError = null;
      _setControllers(custom);
    });
    await _persist();
  }

  Future<void> _persist() async {
    try {
      await MotionTextTemplateStore.save(
        templates: _customTemplates,
        favorites: _favorites,
      );
      if (mounted) setState(() => _storageError = null);
    } catch (error) {
      if (mounted) setState(() => _storageError = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = _filteredTemplates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.auto_awesome_rounded,
                size: 17, color: Color(0xFFA78BFA)),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'Motion Graphics Templates Studio • 40 presets',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
              ),
            ),
            FilterChip(
              label: const Text('Favorites', style: TextStyle(fontSize: 10)),
              selected: _favoritesOnly,
              onSelected: (value) => setState(() => _favoritesOnly = value),
              avatar: const Icon(Icons.favorite_rounded, size: 13),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _searchController,
          style: const TextStyle(fontSize: 11),
          decoration: InputDecoration(
            isDense: true,
            hintText: 'Search titles, hooks, lower thirds, stats, Urdu...',
            prefixIcon: const Icon(Icons.search_rounded, size: 16),
            suffixIcon: _searchController.text.isEmpty
                ? null
                : IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      _searchController.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded, size: 14),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 5),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _categoryChip('all', 'All (40)'),
              for (final category in motionTextCategories)
                _categoryChip(category.id, category.label),
              _categoryChip('custom', 'Custom (${_customTemplates.length})'),
            ],
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) {
            _previewWidth = constraints.maxWidth;
            return SizedBox(
              height: 139,
              child: _loading
                  ? const Center(
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : templates.isEmpty
                      ? const Center(
                          child: Text('No templates match this filter.',
                              style: TextStyle(fontSize: 11)),
                        )
                      : ListView.builder(
                          controller: _previewScroll,
                          scrollDirection: Axis.horizontal,
                          itemCount: templates.length,
                          itemBuilder: (context, index) {
                            const itemWidth = 178.0;
                            final left = index * itemWidth;
                            final visible = left + itemWidth >=
                                    _scrollOffset - itemWidth &&
                                left <=
                                    _scrollOffset +
                                        _previewWidth +
                                        itemWidth;
                            final template = templates[index];
                            return TickerMode(
                              enabled: visible && TickerMode.of(context),
                              child: _MotionTemplateCard(
                                template: template,
                                selected: _editing.id == template.id,
                                favorite: _favorites.contains(template.id),
                                onTap: () => _selectTemplate(template),
                                onFavorite: () => _toggleFavorite(template.id),
                              ),
                            );
                          },
                        ),
            );
          },
        ),
        if (_storageError != null) ...[
          const SizedBox(height: 4),
          Text(
            _storageError!,
            style: const TextStyle(color: Colors.orangeAccent, fontSize: 10),
          ),
        ],
        const Divider(height: 15),
        Row(
          children: [
            Expanded(
              child: Text(
                'Inspector • ${_editing.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
            ),
            IconButton(
              tooltip: 'Save as Custom Template',
              visualDensity: VisualDensity.compact,
              onPressed: widget.isProcessing ? null : _saveCustomTemplate,
              icon: const Icon(Icons.bookmark_add_rounded,
                  size: 17, color: Color(0xFFFACC15)),
            ),
          ],
        ),
        _buildInspector(),
        const SizedBox(height: 7),
        Row(
          children: [
            SizedBox(
              width: 100,
              child: TextField(
                controller: _durationController,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: 11),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Duration (sec)',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: widget.isProcessing
                    ? null
                    : () {
                        final duration =
                            double.tryParse(_durationController.text.trim());
                        if (duration == null ||
                            !duration.isFinite ||
                            duration < 0.8) {
                          setState(() => _storageError =
                              'Timeline clip duration must be at least 0.8 seconds.');
                          return;
                        }
                        widget.onAddToTimeline(
                          _editing.copyWith(
                            text: _titleController.text,
                            subtitle: _subtitleController.text,
                            badge: _badgeController.text,
                          ),
                          durationSec: duration.clamp(0.8, 3600).toDouble(),
                        );
                      },
                icon: const Icon(Icons.add_to_queue_rounded, size: 16),
                label: const Text('Add to Timeline'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _categoryChip(String id, String label) => Padding(
        padding: const EdgeInsets.only(right: 4),
        child: ChoiceChip(
          label: Text(label, style: const TextStyle(fontSize: 9.5)),
          selected: _category == id,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => setState(() => _category = id),
        ),
      );

  Widget _buildInspector() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _nameController,
                style: const TextStyle(fontSize: 10.5),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Preset name',
                ),
                onChanged: (value) =>
                    _update(_editing.copyWith(name: value)),
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 145,
              child: DropdownButtonFormField<String>(
                value: _editing.fontFamily,
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Font family',
                ),
                items: const [
                  'Segoe UI',
                  'Arial',
                  'Georgia',
                  'Consolas',
                  'Tahoma',
                  'Jameel Noori Nastaleeq',
                  'Nirmala UI',
                ]
                    .map((family) => DropdownMenuItem(
                          value: family,
                          child: Text(family,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10)),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    _update(_editing.copyWith(fontFamily: value));
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        TextField(
          controller: _titleController,
          style: const TextStyle(fontSize: 10.5),
          decoration: InputDecoration(
            isDense: true,
            labelText: _editing.isCounter ? 'Counter display preview' : 'Primary text',
          ),
          onChanged: (value) => _update(_editing.copyWith(text: value)),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _subtitleController,
                style: const TextStyle(fontSize: 10.5),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Subtitle',
                ),
                onChanged: (value) =>
                    _update(_editing.copyWith(subtitle: value)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: TextField(
                controller: _badgeController,
                style: const TextStyle(fontSize: 10.5),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Badge',
                ),
                onChanged: (value) => _update(_editing.copyWith(badge: value)),
              ),
            ),
          ],
        ),
        if (_editing.isCounter) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: _numberField(
                  'Counter start',
                  _editing.counterStart,
                  (value) => _update(_editing.copyWith(counterStart: value)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _numberField(
                  'Counter end',
                  _editing.counterEnd,
                  (value) => _update(_editing.copyWith(counterEnd: value)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _textField(
                  'Prefix',
                  _editing.counterPrefix,
                  (value) => _update(_editing.copyWith(counterPrefix: value)),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _textField(
                  'Suffix',
                  _editing.counterSuffix,
                  (value) => _update(_editing.copyWith(counterSuffix: value)),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 5),
        Wrap(
          spacing: 5,
          runSpacing: 3,
          children: [
            _colorButton('Primary', _editing.primaryColor, (value) {
              _update(_editing.copyWith(primaryColor: value));
            }),
            _colorButton('Accent', _editing.accentColor, (value) {
              _update(_editing.copyWith(accentColor: value));
            }),
            _colorButton('Background', _editing.backgroundColor, (value) {
              _update(_editing.copyWith(backgroundColor: value));
            }),
          ],
        ),
        _slider(
          'Font size',
          _editing.fontSize.toDouble(),
          18,
          120,
          (value) => _update(_editing.copyWith(fontSize: value.round())),
          suffix: ' px',
        ),
        SizedBox(
          height: 96,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: ColoredBox(
              color: _color(_editing.backgroundColor),
              child: AnimatedBuilder(
                animation: _inspectorController,
                builder: (context, _) => MotionTextRenderer(
                  template: _editing.copyWith(
                    text: _titleController.text,
                    subtitle: _subtitleController.text,
                    badge: _badgeController.text,
                  ),
                  localSec: _inspectorController.value * 2.2,
                  durationSec: 2.2,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            Expanded(
              child: _slider(
                'Position X',
                _editing.x,
                0,
                1,
                (value) => _update(_editing.copyWith(x: value)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _slider(
                'Position Y',
                _editing.y,
                0,
                1,
                (value) => _update(_editing.copyWith(y: value)),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _slider(
                'Scale',
                _editing.scale,
                0.3,
                2.5,
                (value) => _update(_editing.copyWith(scale: value)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _slider(
                'Opacity',
                _editing.opacity,
                0,
                1,
                (value) => _update(_editing.copyWith(opacity: value)),
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: _slider(
                'Intro',
                _editing.introDuration,
                0.1,
                2.2,
                (value) => _update(_editing.copyWith(introDuration: value)),
                suffix: ' s',
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _slider(
                'Outro',
                _editing.outroDuration,
                0.1,
                1.5,
                (value) => _update(_editing.copyWith(outroDuration: value)),
                suffix: ' s',
              ),
            ),
          ],
        ),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: KeyframeEasing.presets.contains(_editing.easing)
                    ? _editing.easing
                    : 'ease_out',
                isDense: true,
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Easing',
                ),
                items: KeyframeEasing.presets
                    .map((value) => DropdownMenuItem(
                          value: value,
                          child: Text(value, style: const TextStyle(fontSize: 10)),
                        ))
                    .toList(),
                onChanged: (value) {
                  if (value != null) _update(_editing.copyWith(easing: value));
                },
              ),
            ),
            const SizedBox(width: 8),
            DropdownButton<String>(
              value: _editing.align,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'left', child: Text('Left')),
                DropdownMenuItem(value: 'center', child: Text('Center')),
                DropdownMenuItem(value: 'right', child: Text('Right')),
              ],
              onChanged: (value) {
                if (value != null) _update(_editing.copyWith(align: value));
              },
            ),
            Switch(
              value: _editing.isRtl,
              onChanged: (value) => _update(_editing.copyWith(isRtl: value)),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            const Text('RTL', style: TextStyle(fontSize: 10)),
            const SizedBox(width: 4),
            Checkbox(
              value: _editing.isCounter,
              onChanged: (value) =>
                  _update(_editing.copyWith(isCounter: value ?? false)),
              visualDensity: VisualDensity.compact,
            ),
            const Text('Counter', style: TextStyle(fontSize: 10)),
          ],
        ),
      ],
    );
  }

  Widget _colorButton(
    String label,
    String color,
    void Function(String value) update,
  ) =>
      OutlinedButton.icon(
        onPressed: widget.isProcessing
            ? null
            : () => _pickColor(
                  label: 'Pick $label Color',
                  current: color,
                  apply: update,
                ),
        icon: Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: _color(color),
            border: Border.all(color: Colors.white38),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        label: Text(label, style: const TextStyle(fontSize: 9.5)),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          minimumSize: Size.zero,
        ),
      );

  Widget _slider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    String suffix = '',
  }) {
    final bounded = value.clamp(min, max).toDouble();
    return Row(
      children: [
        SizedBox(
          width: 72,
          child: Text(
            '$label: ${bounded.toStringAsFixed(2)}$suffix',
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 9.5),
          ),
        ),
        Expanded(
          child: Slider(
            value: bounded,
            min: min,
            max: max,
            onChanged: widget.isProcessing ? null : onChanged,
            activeColor: const Color(0xFFA78BFA),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ),
      ],
    );
  }

  Widget _numberField(
    String label,
    double value,
    ValueChanged<double> onChanged,
  ) =>
      TextFormField(
        key: ValueKey('${_editing.id}_$label'),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        initialValue: value.toStringAsFixed(1),
        style: const TextStyle(fontSize: 10),
        decoration: InputDecoration(isDense: true, labelText: label),
        onChanged: (text) {
          final parsed = double.tryParse(text);
          if (parsed != null && parsed.isFinite) onChanged(parsed);
        },
      );

  Widget _textField(
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) =>
      TextFormField(
        key: ValueKey('${_editing.id}_$label'),
        initialValue: value,
        style: const TextStyle(fontSize: 10),
        decoration: InputDecoration(isDense: true, labelText: label),
        onChanged: onChanged,
      );

  static Color _color(String hex) {
    final clean = hex.replaceFirst('#', '');
    final parsed = int.tryParse(clean, radix: 16);
    return parsed == null ? Colors.white : Color(0xFF000000 | parsed);
  }
}

class _MotionTemplateCard extends StatefulWidget {
  final MotionTextTemplate template;
  final bool selected;
  final bool favorite;
  final VoidCallback onTap;
  final VoidCallback onFavorite;

  const _MotionTemplateCard({
    required this.template,
    required this.selected,
    required this.favorite,
    required this.onTap,
    required this.onFavorite,
  });

  @override
  State<_MotionTemplateCard> createState() => _MotionTemplateCardState();
}

class _MotionTemplateCardState extends State<_MotionTemplateCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2200),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 170,
        child: Card(
          clipBehavior: Clip.antiAlias,
          margin: const EdgeInsets.only(right: 7, bottom: 3, top: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: widget.selected
                  ? const Color(0xFFA78BFA)
                  : Colors.white24,
              width: widget.selected ? 1.4 : 0.7,
            ),
          ),
          child: InkWell(
            onTap: widget.onTap,
            child: Column(
              children: [
                Expanded(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ColoredBox(
                        color: _color(widget.template.backgroundColor),
                      ),
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) => MotionTextRenderer(
                          template: widget.template,
                          localSec: _controller.value * 2.2,
                          durationSec: 2.2,
                        ),
                      ),
                      Positioned(
                        top: 1,
                        right: 1,
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          iconSize: 15,
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints.tightFor(width: 24, height: 24),
                          onPressed: widget.onFavorite,
                          icon: Icon(
                            widget.favorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            color: widget.favorite
                                ? Colors.pinkAccent
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  height: 32,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.template.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 9.5),
                          ),
                        ),
                        if (widget.template.isRtl)
                          const Padding(
                            padding: EdgeInsets.only(left: 3),
                            child: Text('RTL',
                                style: TextStyle(
                                    fontSize: 8, color: Colors.amberAccent)),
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

  static Color _color(String hex) {
    final parsed = int.tryParse(hex.replaceFirst('#', ''), radix: 16);
    return parsed == null ? const Color(0xFF101827) : Color(0xFF000000 | parsed);
  }
}
