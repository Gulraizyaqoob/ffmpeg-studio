import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/online_ai_video_service.dart';
import 'color_picker_dialog.dart';

/// Free Online Open-Source AI Video Generator Card (Cloud ZeroGPU — ZERO Local GPU/RAM Load!)
/// Lets users generate AI videos online using open-source models (Wan 2.1, LTX-Video, CogVideoX,
/// HunyuanVideo, Custom HF Space, HF Inference Router, or Instant Online AI Cinema Motion)
/// and insert them directly onto V1 Timeline or V2 B-Roll!
class OnlineAiVideoCard extends StatefulWidget {
  final bool isProcessing;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String path, {required bool asOverlayV2})
      onVideoGenerated;

  const OnlineAiVideoCard({
    super.key,
    required this.isProcessing,
    required this.onStatusUpdate,
    required this.onVideoGenerated,
  });

  @override
  State<OnlineAiVideoCard> createState() => _OnlineAiVideoCardState();
}

class _OnlineAiVideoCardState extends State<OnlineAiVideoCard> {
  final TextEditingController _promptCtrl = TextEditingController();
  final TextEditingController _customSpaceCtrl = TextEditingController();
  String _selectedModel = 'auto';
  String _aspectRatio = '16:9';
  int _durationSec = 5;
  String _cameraMotion = 'zoom_in';
  bool _addToV2 = false;
  bool _allowCinemaFallback = true;
  String? _refImagePath;
  bool _isScanningSpaces = false;
  bool _isGenerating = false;
  List<OnlineVideoSpaceInfo> _liveSpaces = [];
  String _lastNote = '';

  static const List<String> _samplePrompts = [
    'Cinematic drone flight over snow-capped mountains at golden sunrise',
    'Futuristic neon cyberpunk street in rain with glowing reflections',
    'Slow motion turquoise ocean waves crashing on golden beach',
    'Peaceful Islamic mosque courtyard with warm golden morning light',
  ];

  @override
  void initState() {
    super.initState();
    OnlineAiVideoService.ensureSettingsLoaded();
    _customSpaceCtrl.text = OnlineAiVideoService.customSpaceId;
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    _customSpaceCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickReferenceImage() async {
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Optional Image for Image-to-Video',
      type: FileType.image,
    );
    if (res != null && res.files.single.path != null && mounted) {
      setState(() => _refImagePath = res.files.single.path!);
    }
  }

  Future<void> _scanLiveSpaces() async {
    if (_isScanningSpaces) return;
    setState(() {
      _isScanningSpaces = true;
      _liveSpaces = [];
    });
    try {
      final batches = await Future.wait([
        OnlineAiVideoService.discoverRunningSpaces('LTX-Video', limit: 5),
        OnlineAiVideoService.discoverRunningSpaces('Wan2.1', limit: 5),
        OnlineAiVideoService.discoverRunningSpaces('CogVideoX', limit: 4),
      ]);
      final seen = <String>{};
      final all = <OnlineVideoSpaceInfo>[];
      for (final b in batches) {
        for (final s in b) {
          if (seen.add(s.spaceId.toLowerCase())) all.add(s);
        }
      }
      if (!mounted) return;
      setState(() {
        _isScanningSpaces = false;
        _liveSpaces = all;
        _lastNote = all.isEmpty
            ? 'No live public ZeroGPU Spaces responded right now — Instant Online AI Cinema is ready anytime!'
            : 'Found ${all.length} RUNNING free open-source cloud GPU Spaces (tap any to select)!';
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _isScanningSpaces = false;
          _lastNote = 'Scan failed: $e';
        });
      }
    }
  }

  Future<void> _openHfTokenDialog() async {
    final ctrl = TextEditingController(text: OnlineAiVideoService.hfToken);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioTheme.current.bgPanel,
        title: const Row(
          children: [
            Icon(Icons.cloud_done_rounded, size: 17, color: Color(0xFF22D3EE)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Free Hugging Face Token (Optional)',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 410,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Public ZeroGPU Spaces & Online AI Cinema work without any token!\n'
                'Adding a free Hugging Face Read token (huggingface.co/settings/tokens) unlocks higher cloud GPU quota + direct HF Inference Router for Wan 2.1 & LTX-Video.',
                style: TextStyle(fontSize: 11, color: Colors.white70, height: 1.35),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: ctrl,
                style: const TextStyle(fontSize: 11.5),
                decoration: const InputDecoration(
                  labelText: 'Hugging Face Token (hf_...)',
                  hintText: 'hf_xxxxxxxxxxxxxxxxx',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              OnlineAiVideoService.saveSettings(newHfToken: ctrl.text.trim());
              Navigator.pop(ctx, true);
            },
            icon: const Icon(Icons.save_rounded, size: 14),
            label: const Text('Save Token'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _generateVideo() async {
    final prompt = _promptCtrl.text.trim();
    if (prompt.isEmpty) {
      setState(() => _lastNote = 'Please enter a video prompt (English or Urdu) first.');
      return;
    }
    if (widget.isProcessing || _isGenerating) return;

    if (_selectedModel == 'custom_space') {
      OnlineAiVideoService.saveSettings(newCustomSpaceId: _customSpaceCtrl.text.trim());
    }

    setState(() {
      _isGenerating = true;
      _lastNote = 'Connecting to free online open-source cloud model...';
    });
    widget.onStatusUpdate(true, 'Starting Free Online AI Video Generator...', 0.05);

    try {
      final res = await OnlineAiVideoService.generateVideo(
        prompt: prompt,
        modelId: _selectedModel,
        aspectRatio: _aspectRatio,
        durationSec: _durationSec,
        referenceImagePath: _refImagePath,
        overrideSpaceId: _selectedModel == 'custom_space'
            ? _customSpaceCtrl.text.trim()
            : null,
        cameraMotion: _cameraMotion,
        allowCinemaFallback: _allowCinemaFallback,
        onProgress: (msg, prog) {
          if (mounted) {
            setState(() => _lastNote = msg);
          }
          widget.onStatusUpdate(true, msg, prog);
        },
      );
      if (!mounted) return;
      await widget.onVideoGenerated(res.filePath, asOverlayV2: _addToV2);
      setState(() => _lastNote = res.detailNote);
      widget.onStatusUpdate(
        false,
        'AI Video Added (${_addToV2 ? "V2" : "V1"}): ${p.basename(res.filePath)}',
        1.0,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _lastNote = '$e');
        widget.onStatusUpdate(false, 'Online AI Video Error: $e', 0.0);
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final hasToken = OnlineAiVideoService.hfToken.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Info Banner: 100% Online Cloud — Zero Local GPU Load!
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: const Color(0xFF22C55E).withAlpha(22),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: const Color(0xFF22C55E).withAlpha(80)),
          ),
          child: Row(
            children: [
              const Icon(Icons.cloud_queue_rounded,
                  size: 14, color: Color(0xFF4ADE80)),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '100% Online Free Open-Source Models — Zero load on your PC!',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFBBF7D0),
                  ),
                ),
              ),
              InkWell(
                onTap: _openHfTokenDialog,
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: hasToken
                        ? const Color(0xFF22C55E).withAlpha(45)
                        : th.bgPanel,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(
                      color: hasToken
                          ? const Color(0xFF4ADE80)
                          : Colors.white24,
                    ),
                  ),
                  child: Text(
                    hasToken ? 'HF ✓' : 'HF Token',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: hasToken ? const Color(0xFF86EFAC) : Colors.white70,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),

        // Open-Source Model Selector
        DropdownButtonFormField<String>(
          value: _selectedModel,
          isDense: true,
          isExpanded: true,
          dropdownColor: th.bgPanel,
          style: const TextStyle(fontSize: 11, color: Colors.white),
          decoration: const InputDecoration(
            labelText: 'Free Online Open-Source Model',
            isDense: true,
          ),
          items: [
            for (final m in OnlineAiVideoService.modelOptions)
              DropdownMenuItem(
                value: m.id,
                child: Text(m.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (_isGenerating || widget.isProcessing)
              ? null
              : (v) => setState(() => _selectedModel = v ?? 'auto'),
        ),

        if (_selectedModel == 'custom_space') ...[
          const SizedBox(height: 6),
          TextField(
            controller: _customSpaceCtrl,
            style: const TextStyle(fontSize: 11),
            decoration: const InputDecoration(
              isDense: true,
              labelText: 'Hugging Face Space ID (e.g. Lightricks/LTX-Video-Fast)',
            ),
          ),
        ],

        const SizedBox(height: 6),
        // Prompt Input (English or Urdu)
        TextField(
          controller: _promptCtrl,
          maxLines: 3,
          textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(_promptCtrl.text)
              ? TextDirection.rtl
              : TextDirection.ltr,
          style: const TextStyle(fontSize: 11.5),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'Video Prompt (English or Urdu)',
            hintText:
                'Describe the video scene (e.g. Cinematic sunset over mountains, drone shot)...',
            alignLabelWithHint: true,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 5),

        // Quick Sample Prompt Chips
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final sp in _samplePrompts)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: InkWell(
                    onTap: () => setState(() => _promptCtrl.text = sp),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6.5, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: th.bgInput,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: th.border),
                      ),
                      child: Text(
                        sp.length > 26 ? '${sp.substring(0, 26)}…' : sp,
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white70),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),

        // Ratio + Duration + Target Track Row
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _aspectRatio,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Ratio',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                ),
                items: const [
                  DropdownMenuItem(value: '16:9', child: Text('16:9 HD')),
                  DropdownMenuItem(value: '9:16', child: Text('9:16 Reels')),
                  DropdownMenuItem(value: '1:1', child: Text('1:1 Square')),
                ],
                onChanged: (_isGenerating || widget.isProcessing)
                    ? null
                    : (v) => setState(() => _aspectRatio = v ?? '16:9'),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _durationSec,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Length',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                ),
                items: const [
                  DropdownMenuItem(value: 3, child: Text('3 sec')),
                  DropdownMenuItem(value: 5, child: Text('5 sec')),
                  DropdownMenuItem(value: 8, child: Text('8 sec')),
                ],
                onChanged: (_isGenerating || widget.isProcessing)
                    ? null
                    : (v) => setState(() => _durationSec = v ?? 5),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: DropdownButtonFormField<String>(
                value: _cameraMotion,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 10.5, color: Colors.white),
                decoration: const InputDecoration(
                  labelText: 'Motion',
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 6, vertical: 5),
                ),
                items: const [
                  DropdownMenuItem(value: 'zoom_in', child: Text('Zoom In')),
                  DropdownMenuItem(value: 'zoom_out', child: Text('Zoom Out')),
                  DropdownMenuItem(value: 'pan_left', child: Text('Pan Left')),
                  DropdownMenuItem(value: 'pan_right', child: Text('Pan Right')),
                  DropdownMenuItem(value: 'drone_rise', child: Text('Drone Up')),
                ],
                onChanged: (_isGenerating || widget.isProcessing)
                    ? null
                    : (v) => setState(() => _cameraMotion = v ?? 'zoom_in'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),

        // Optional Reference Image (Image-to-Video) + Scan Live Free Spaces
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  minimumSize: Size.zero,
                ),
                onPressed: (_isGenerating || widget.isProcessing)
                    ? null
                    : _pickReferenceImage,
                icon: const Icon(Icons.image_outlined, size: 13),
                label: Text(
                  _refImagePath == null
                      ? 'Image-to-Video (Opt)'
                      : p.basename(_refImagePath!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
            if (_refImagePath != null) ...[
              const SizedBox(width: 3),
              InkWell(
                onTap: () => setState(() => _refImagePath = null),
                child: const Icon(Icons.close_rounded,
                    size: 14, color: Colors.white54),
              ),
            ],
            const SizedBox(width: 5),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
                minimumSize: Size.zero,
              ),
              onPressed: _isScanningSpaces ? null : _scanLiveSpaces,
              icon: _isScanningSpaces
                  ? const SizedBox(
                      width: 11,
                      height: 11,
                      child: CircularProgressIndicator(strokeWidth: 1.8),
                    )
                  : const Icon(Icons.radar_rounded, size: 13),
              label: const Text('Live GPUs', style: TextStyle(fontSize: 10)),
            ),
          ],
        ),

        if (_liveSpaces.isNotEmpty) ...[
          const SizedBox(height: 5),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final sp in _liveSpaces.take(6))
                InkWell(
                  onTap: () {
                    setState(() {
                      _selectedModel = 'custom_space';
                      _customSpaceCtrl.text = sp.spaceId;
                      _lastNote = 'Selected live Space: ${sp.spaceId}';
                    });
                  },
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF22C55E).withAlpha(28),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: const Color(0xFF22C55E).withAlpha(110)),
                    ),
                    child: Text(
                      '● ${sp.spaceId}',
                      style: const TextStyle(
                          fontSize: 9.5, color: Color(0xFF86EFAC)),
                    ),
                  ),
                ),
            ],
          ),
        ],

        // Toggles: V1 vs V2 + Smart Fallback
        Row(
          children: [
            Expanded(
              child: CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: const Color(0xFF06B6D4),
                title: const Text(
                  'Instant Cinema fallback if GPU busy',
                  style: TextStyle(fontSize: 9.8, color: Colors.white70),
                ),
                value: _allowCinemaFallback,
                onChanged: (_isGenerating || widget.isProcessing)
                    ? null
                    : (v) => setState(() => _allowCinemaFallback = v ?? true),
              ),
            ),
            InkWell(
              onTap: () => setState(() => _addToV2 = !_addToV2),
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6.5, vertical: 3.5),
                decoration: BoxDecoration(
                  color: _addToV2
                      ? const Color(0xFFA855F7).withAlpha(45)
                      : const Color(0xFF06B6D4).withAlpha(35),
                  borderRadius: BorderRadius.circular(5),
                  border: Border.all(
                    color: _addToV2
                        ? const Color(0xFFC084FC)
                        : const Color(0xFF22D3EE),
                  ),
                ),
                child: Text(
                  _addToV2 ? '→ V2' : '→ V1',
                  style: const TextStyle(
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white),
                ),
              ),
            ),
          ],
        ),

        // Generate / Cancel Action Row
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF8B5CF6),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 8.5),
                  minimumSize: Size.zero,
                ),
                onPressed: (_isGenerating || widget.isProcessing)
                    ? null
                    : _generateVideo,
                icon: _isGenerating
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 15),
                label: Text(
                  _isGenerating
                      ? 'Generating Online...'
                      : 'Generate Free AI Video Online',
                  style: const TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            if (_isGenerating) ...[
              const SizedBox(width: 5),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  minimumSize: Size.zero,
                ),
                onPressed: () {
                  OnlineAiVideoService.cancelActiveGeneration();
                  setState(() => _lastNote = 'Cancelling...');
                },
                child: const Text('Stop', style: TextStyle(fontSize: 10.5)),
              ),
            ],
          ],
        ),

        if (_lastNote.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(
            _lastNote,
            style: const TextStyle(fontSize: 10, color: Colors.white60, height: 1.3),
          ),
        ],
      ],
    );
  }
}
