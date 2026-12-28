import 'dart:io';
import 'package:flutter/material.dart';
import '../models/editor_models.dart';
import '../models/project_template.dart';
import '../services/ffmpeg_service.dart';
import '../services/project_template_service.dart';

class ProjectTemplatesDialog extends StatefulWidget {
  final List<VideoClipItem> clips;
  final List<TimelineLayer> layers;
  final Map<String, LayerStyle> layerStyles;
  final Future<void> Function(ProjectTemplate template) onApply;

  const ProjectTemplatesDialog({
    super.key,
    required this.clips,
    required this.layers,
    required this.layerStyles,
    required this.onApply,
  });

  @override
  State<ProjectTemplatesDialog> createState() => _ProjectTemplatesDialogState();
}

class _ProjectTemplatesDialogState extends State<ProjectTemplatesDialog> {
  final _nameController = TextEditingController();
  List<ProjectTemplate> _templates = const [];
  String? _introId;
  String? _outroId;
  String? _watermarkId;
  String? _lowerThirdId;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final templates = await ProjectTemplateService.loadTemplates();
      if (mounted) {
        setState(() {
          _templates = templates;
          _loading = false;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Could not load project templates: $error';
        });
      }
    }
  }

  VideoClipItem? _clipById(String? id) {
    for (final clip in widget.clips) {
      if (clip.id == id) return clip;
    }
    return null;
  }

  TimelineLayer? _layerById(String? id) {
    for (final layer in widget.layers) {
      if (layer.id == id) return layer;
    }
    return null;
  }

  Future<void> _saveCurrentSetup() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a template name.');
      return;
    }
    final watermark = _layerById(_watermarkId);
    final lowerThird = _layerById(_lowerThirdId);
    final template = ProjectTemplate(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      name: name,
      introClip: _clipById(_introId)?.toJson(),
      outroClip: _clipById(_outroId)?.toJson(),
      watermarkLayer:
          watermark == null ? null : ProjectFileService.layerToJson(watermark),
      watermarkStyle: watermark == null
          ? null
          : (widget.layerStyles[watermark.id] ?? LayerStyle()).toJson(),
      lowerThirdLayer: lowerThird == null
          ? null
          : ProjectFileService.layerToJson(lowerThird),
      lowerThirdStyle: lowerThird == null
          ? null
          : (widget.layerStyles[lowerThird.id] ?? LayerStyle()).toJson(),
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ProjectTemplateService.saveTemplate(template);
      _nameController.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not save template: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(ProjectTemplate template) async {
    final controller = TextEditingController(text: template.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename template'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Template name'),
          onSubmitted: (value) => Navigator.pop(context, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(context, controller.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.trim().isEmpty) return;
    await _runTemplateOperation(
      () => ProjectTemplateService.renameTemplate(template.id, name),
      'Could not rename template',
    );
  }

  Future<void> _delete(ProjectTemplate template) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete template?'),
        content: Text('Delete "${template.name}" from this computer?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _runTemplateOperation(
      () => ProjectTemplateService.deleteTemplate(template.id),
      'Could not delete template',
    );
  }

  Future<void> _apply(ProjectTemplate template) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onApply(template);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not apply template: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runTemplateOperation(
    Future<void> Function() operation,
    String failureText,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await operation();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = '$failureText: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final watermarkLayers = widget.layers
        .where((layer) => layer.type == 'image' || layer.type == 'text')
        .toList();
    final textLayers =
        widget.layers.where((layer) => layer.type == 'text').toList();
    return AlertDialog(
      title: const Text('Project Templates'),
      content: SizedBox(
        width: 700,
        height: 570,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error!,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Save current channel setup as',
                      hintText: 'e.g. Weekly Upload Branding',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _clipDropdown(
                        label: 'Intro clip',
                        value: _introId,
                        onChanged: (id) => setState(() => _introId = id),
                      ),
                      _clipDropdown(
                        label: 'Outro clip',
                        value: _outroId,
                        onChanged: (id) => setState(() => _outroId = id),
                      ),
                      _layerDropdown(
                        label: 'Watermark (image/text)',
                        layers: watermarkLayers,
                        value: _watermarkId,
                        onChanged: (id) => setState(() => _watermarkId = id),
                      ),
                      _layerDropdown(
                        label: 'Lower Third preset (text layer)',
                        layers: textLayers,
                        value: _lowerThirdId,
                        onChanged: (id) => setState(() => _lowerThirdId = id),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.icon(
                      onPressed: _busy ? null : _saveCurrentSetup,
                      icon: const Icon(Icons.save_rounded, size: 17),
                      label: const Text('Save Template'),
                    ),
                  ),
                  const Divider(height: 18),
                  Expanded(
                    child: _templates.isEmpty
                        ? const Center(child: Text('No saved templates yet.'))
                        : ListView.builder(
                            itemCount: _templates.length,
                            itemBuilder: (context, index) {
                              final template = _templates[index];
                              final missing = template.missingFiles;
                              return Card(
                                child: ListTile(
                                  leading: Icon(
                                    missing.isEmpty
                                        ? Icons.video_library_outlined
                                        : Icons.warning_amber_rounded,
                                    color: missing.isEmpty
                                        ? Colors.cyanAccent
                                        : Colors.orangeAccent,
                                  ),
                                  title: Text(template.name),
                                  subtitle: Text(missing.isEmpty
                                      ? 'Intro/Outro, watermark and Lower Third preset'
                                      : 'Missing file(s): ${missing.map((path) => File(path).uri.pathSegments.last).join(', ')}'),
                                  trailing: Wrap(
                                    spacing: 4,
                                    children: [
                                      IconButton(
                                        tooltip: 'Apply template',
                                        onPressed: _busy
                                            ? null
                                            : () => _apply(template),
                                        icon: const Icon(
                                            Icons.play_arrow_rounded),
                                      ),
                                      IconButton(
                                        tooltip: 'Rename template',
                                        onPressed:
                                            _busy ? null : () => _rename(template),
                                        icon: const Icon(Icons.edit_outlined),
                                      ),
                                      IconButton(
                                        tooltip: 'Delete template',
                                        onPressed:
                                            _busy ? null : () => _delete(template),
                                        icon:
                                            const Icon(Icons.delete_outline),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _clipDropdown({
    required String label,
    required String? value,
    required ValueChanged<String?> onChanged,
  }) {
    return SizedBox(
      width: 335,
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          const DropdownMenuItem<String>(
            value: null,
            child: Text('None'),
          ),
          for (final clip in widget.clips)
            DropdownMenuItem<String>(
              value: clip.id,
              child: Text(clip.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }

  Widget _layerDropdown({
    required String label,
    required List<TimelineLayer> layers,
    required String? value,
    required ValueChanged<String?> onChanged,
  }) {
    return SizedBox(
      width: 335,
      child: DropdownButtonFormField<String>(
        value: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [
          const DropdownMenuItem<String>(
            value: null,
            child: Text('None'),
          ),
          for (final layer in layers)
            DropdownMenuItem<String>(
              value: layer.id,
              child: Text(layer.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
