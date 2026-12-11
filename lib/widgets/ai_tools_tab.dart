import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import '../services/ai_tools_service.dart';

class AiToolsTab extends StatefulWidget {
  final bool hasVideos;
  final bool isProcessing;
  final String? activeVideoPath;
  final String activeFontPath;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final void Function(String videoPath) onVideoReady;
  final void Function(String outputPath) onOutputReady;

  const AiToolsTab({
    super.key,
    required this.hasVideos,
    required this.isProcessing,
    required this.activeVideoPath,
    required this.activeFontPath,
    required this.onStatusUpdate,
    required this.onVideoReady,
    required this.onOutputReady,
  });

  @override
  State<AiToolsTab> createState() => _AiToolsTabState();
}

class _AiToolsTabState extends State<AiToolsTab> {
  // AI Voice Noise Removal
  double _noiseStrength = 0.85;
  bool _cutLowRumble = true;

  // Auto Silence Remover
  double _silenceThresholdDb = -30.0;
  double _minSilenceSec = 0.5;

  // yt-dlp
  final _urlCtrl = TextEditingController();
  bool _audioOnly = false;

  // whisper.cpp
  String _whisperLang = 'auto';
  String _whisperModel = 'small';
  bool _burnCaptions = true;

  // Motion Graphics / Remotion
  String _motionTemplate = 'slide_title';
  final _motionTextCtrl = TextEditingController(text: 'Subscribe Now!');
  final _motionStartCtrl = TextEditingController(text: '1');
  final _motionEndCtrl = TextEditingController(text: '6');

  String? _remotionProjectDir;
  final _remotionCompCtrl = TextEditingController(text: 'MyComp');

  @override
  void dispose() {
    _urlCtrl.dispose();
    _motionTextCtrl.dispose();
    _motionStartCtrl.dispose();
    _motionEndCtrl.dispose();
    _remotionCompCtrl.dispose();
    super.dispose();
  }

  Widget _card(String title, Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withAlpha(15)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF22D3EE))),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Future<void> _handleNoiseRemoval() async {
    if (widget.activeVideoPath == null) return;
    widget.onStatusUpdate(true, 'Cleaning background voice noise...', 0.05);
    try {
      final out = await AiToolsService.removeVoiceNoise(
        widget.activeVideoPath!,
        strength: _noiseStrength,
        cutLowRumble: _cutLowRumble,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Clean voice saved & loaded: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleRemoveSilence() async {
    if (widget.activeVideoPath == null) return;
    widget.onStatusUpdate(true, 'Scanning video for silent pauses...', 0.05);
    try {
      final out = await AiToolsService.removeSilenceFromVideo(
        widget.activeVideoPath!,
        thresholdDb: _silenceThresholdDb,
        minSilenceSec: _minSilenceSec,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Silence removed & loaded: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleDownload() async {
    if (_urlCtrl.text.trim().isEmpty) return;
    widget.onStatusUpdate(true, 'Starting yt-dlp download...', 0.05);
    try {
      final path = await AiToolsService.downloadWithYtDlp(
        _urlCtrl.text,
        audioOnly: _audioOnly,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(path);
      widget.onVideoReady(path);
      widget.onStatusUpdate(
          false, 'Downloaded & loaded: ${p.basename(path)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleWhisper() async {
    if (widget.activeVideoPath == null) return;
    widget.onStatusUpdate(
        true, 'Running offline whisper.cpp ($_whisperModel)...', 0.05);
    try {
      final out = await AiToolsService.generateAutoCaptions(
        widget.activeVideoPath!,
        language: _whisperLang,
        modelSize: _whisperModel,
        burnIntoVideo: _burnCaptions,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onStatusUpdate(
          false, 'Whisper done! Saved: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleMotionGraphic() async {
    if (widget.activeVideoPath == null) return;
    widget.onStatusUpdate(
        true, 'Rendering motion graphic ($_motionTemplate)...', 0.2);
    try {
      final out = await AiToolsService.applyMotionGraphic(
        widget.activeVideoPath!,
        template: _motionTemplate,
        text: _motionTextCtrl.text,
        fontPath: widget.activeFontPath,
        startSec: double.tryParse(_motionStartCtrl.text) ?? 1.0,
        endSec: double.tryParse(_motionEndCtrl.text) ?? 6.0,
        onProgress: (prog) =>
            widget.onStatusUpdate(true, 'Rendering motion graphic...', prog),
      );
      widget.onOutputReady(out);
      widget.onStatusUpdate(
          false, 'Motion graphic saved: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleRemotionCli() async {
    if (_remotionProjectDir == null || _remotionCompCtrl.text.trim().isEmpty) {
      return;
    }
    widget.onStatusUpdate(true, 'Rendering Remotion composition...', 0.1);
    try {
      final out = await AiToolsService.renderRemotionProject(
        _remotionProjectDir!,
        _remotionCompCtrl.text.trim(),
        onStatus: (msg) => widget.onStatusUpdate(true, msg, 0.4),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Remotion render added to timeline: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final busy = widget.isProcessing;
    final modelReady = AiToolsService.isModelReady(_whisperModel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 0. AI Voice Noise Removal (Offline Neural RNNoise)
        _card(
          'AI Voice Noise Removal (Offline Neural)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Noise Reduction Strength:',
                      style: TextStyle(fontSize: 12)),
                  Text('${(_noiseStrength * 100).round()}%',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _noiseStrength,
                min: 0.2,
                max: 1.0,
                divisions: 16,
                activeColor: const Color(0xFF06B6D4),
                onChanged:
                    busy ? null : (v) => setState(() => _noiseStrength = v),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Cut Low Fan / AC Hum (80Hz Filter)',
                    style: TextStyle(fontSize: 12)),
                value: _cutLowRumble,
                activeColor: const Color(0xFFA855F7),
                onChanged:
                    busy ? null : (v) => setState(() => _cutLowRumble = v),
              ),
              ElevatedButton.icon(
                onPressed:
                    (busy || !widget.hasVideos) ? null : _handleNoiseRemoval,
                icon: const Icon(Icons.graphic_eq_rounded, size: 16),
                label: Text(AiToolsService.isRnnoiseReady
                    ? 'Remove Background Noise (AI Ready)'
                    : 'Remove Background Noise'),
              ),
            ],
          ),
        ),

        // 1. Auto Silence Remover (Jump-Cut Pauses)
        _card(
          'Auto Silence Remover (Jump-Cut Pauses)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Silence Threshold:',
                      style: TextStyle(fontSize: 12)),
                  Text('${_silenceThresholdDb.round()} dB',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _silenceThresholdDb,
                min: -50.0,
                max: -15.0,
                divisions: 35,
                activeColor: const Color(0xFF06B6D4),
                onChanged: busy
                    ? null
                    : (v) => setState(() => _silenceThresholdDb = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Min Pause Length:',
                      style: TextStyle(fontSize: 12)),
                  Text('${_minSilenceSec.toStringAsFixed(1)} sec',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFA855F7))),
                ],
              ),
              Slider(
                value: _minSilenceSec,
                min: 0.2,
                max: 2.0,
                divisions: 18,
                activeColor: const Color(0xFFA855F7),
                onChanged:
                    busy ? null : (v) => setState(() => _minSilenceSec = v),
              ),
              ElevatedButton.icon(
                onPressed:
                    (busy || !widget.hasVideos) ? null : _handleRemoveSilence,
                icon: const Icon(Icons.content_cut_rounded, size: 16),
                label: const Text('Auto-Cut Silent Pauses'),
              ),
            ],
          ),
        ),

        // 2. yt-dlp Video Downloader
        _card(
          'yt-dlp Downloader (YouTube / Reels / TikTok)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Paste Video URL',
                  hintText: 'https://youtube.com/watch?v=...',
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Audio Only (MP3)',
                    style: TextStyle(fontSize: 12)),
                value: _audioOnly,
                activeColor: const Color(0xFF06B6D4),
                onChanged: busy ? null : (v) => setState(() => _audioOnly = v),
              ),
              ElevatedButton.icon(
                onPressed: busy ? null : _handleDownload,
                icon: const Icon(Icons.download_rounded, size: 16),
                label: const Text('Download to Timeline'),
              ),
            ],
          ),
        ),

        // 3. whisper.cpp Auto Captions (Base + Small Models)
        _card(
          'whisper.cpp Auto-Captions (Offline AI)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _whisperLang,
                decoration: const InputDecoration(labelText: 'Spoken Language'),
                items: const [
                  DropdownMenuItem(value: 'auto', child: Text('Auto Detect')),
                  DropdownMenuItem(value: 'ur', child: Text('Urdu (اردو)')),
                  DropdownMenuItem(value: 'hi', child: Text('Hindi (हिन्दी)')),
                  DropdownMenuItem(value: 'en', child: Text('English')),
                  DropdownMenuItem(value: 'it', child: Text('Italian')),
                ],
                onChanged: busy
                    ? null
                    : (v) {
                        setState(() {
                          _whisperLang = v ?? 'auto';
                          if (_whisperLang == 'ur' || _whisperLang == 'hi') {
                            _whisperModel = 'small';
                          }
                        });
                      },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _whisperModel,
                decoration:
                    const InputDecoration(labelText: 'Offline AI Model'),
                items: const [
                  DropdownMenuItem(
                      value: 'small',
                      child: Text('Small (~488 MB - Best for Urdu/Hindi)')),
                  DropdownMenuItem(
                      value: 'base', child: Text('Base (~148 MB - Fastest)')),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() => _whisperModel = v ?? 'small'),
              ),
              const SizedBox(height: 4),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Burn Subtitles Directly onto Video',
                    style: TextStyle(fontSize: 12)),
                value: _burnCaptions,
                activeColor: const Color(0xFFA855F7),
                onChanged:
                    busy ? null : (v) => setState(() => _burnCaptions = v),
              ),
              ElevatedButton.icon(
                onPressed: (busy || !widget.hasVideos) ? null : _handleWhisper,
                icon: const Icon(Icons.closed_caption_rounded, size: 16),
                label: Text(modelReady
                    ? 'Generate Captions (Offline Ready)'
                    : 'Download Model & Generate'),
              ),
            ],
          ),
        ),

        // 4. Built-in Motion Graphics + Remotion CLI Bridge
        _card(
          'Motion Graphics & Remotion Studio',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                value: _motionTemplate,
                decoration:
                    const InputDecoration(labelText: 'Built-in Motion Template'),
                items: const [
                  DropdownMenuItem(
                      value: 'slide_title',
                      child: Text('Animated Slide-In Title')),
                  DropdownMenuItem(
                      value: 'fade_title', child: Text('Smooth Fade Title')),
                  DropdownMenuItem(
                      value: 'lower_third',
                      child: Text('News / Creator Lower Third')),
                  DropdownMenuItem(
                      value: 'progress_bar', child: Text('Reels Progress Bar')),
                ],
                onChanged: busy
                    ? null
                    : (v) =>
                        setState(() => _motionTemplate = v ?? 'slide_title'),
              ),
              const SizedBox(height: 8),
              if (_motionTemplate != 'progress_bar') ...[
                TextField(
                  controller: _motionTextCtrl,
                  decoration: const InputDecoration(labelText: 'Animated Text'),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _motionStartCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Start (sec)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _motionEndCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'End (sec)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed:
                    (busy || !widget.hasVideos) ? null : _handleMotionGraphic,
                icon: const Icon(Icons.animation_rounded, size: 16),
                label: const Text('Render Motion Graphic'),
              ),
              const Divider(height: 20),
              const Text('Remotion Project Renderer (Node.js CLI)',
                  style: TextStyle(fontSize: 11.5, color: Colors.white60)),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final dir = await FilePicker.platform.getDirectoryPath(
                            dialogTitle: 'Select Remotion Project Folder');
                        if (dir != null) {
                          setState(() => _remotionProjectDir = dir);
                        }
                      },
                icon: const Icon(Icons.folder_rounded, size: 15),
                label: Text(
                  _remotionProjectDir == null
                      ? 'Select Remotion Folder'
                      : p.basename(_remotionProjectDir!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _remotionCompCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Composition ID'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: (busy || _remotionProjectDir == null)
                        ? null
                        : _handleRemotionCli,
                    child: const Text('Render'),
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
