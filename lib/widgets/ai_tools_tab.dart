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
  // 0A. AI Voice Noise Removal
  double _noiseStrength = 0.85;
  bool _cutLowRumble = true;

  // 0B. Studio Voice Enhancer
  bool _warmBass = true;
  bool _crispTreble = true;
  double _targetLufs = -14.0;

  // 0C. Ken Burns Image Animator
  String? _kenBurnsImagePath;
  String _kenBurnsMotion = 'zoom_in';
  double _kenBurnsDuration = 6.0;

  // 0D. Green Screen / Chroma Key
  String? _greenScreenPath;
  String _chromaKeyColor = '0x00FF00';
  double _chromaSimilarity = 0.25;
  double _chromaBlend = 0.10;
  final _chromaStartCtrl = TextEditingController(text: '0');

  // 1. Auto Silence Remover
  double _silenceThresholdDb = -30.0;
  double _minSilenceSec = 0.5;

  // 2. yt-dlp
  final _urlCtrl = TextEditingController();
  bool _audioOnly = false;

  // 3. whisper.cpp + Styled Pop-Up Captions
  String _whisperLang = 'auto';
  String _whisperModel = 'small';
  bool _burnCaptions = true;
  bool _styledPopUpCaptions = true;
  String _captionColorAss = '&H0000FFFF'; // Yellow
  double _captionFontSize = 24.0;

  // 4. Motion Graphics / Remotion
  String _motionTemplate = 'slide_title';
  final _motionTextCtrl = TextEditingController(text: 'Subscribe Now!');
  final _motionStartCtrl = TextEditingController(text: '1');
  final _motionEndCtrl = TextEditingController(text: '6');

  String? _remotionProjectDir;
  final _remotionCompCtrl = TextEditingController(text: 'MyComp');

  @override
  void dispose() {
    _chromaStartCtrl.dispose();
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

  Future<void> _handleStudioVoice() async {
    if (widget.activeVideoPath == null) return;
    widget.onStatusUpdate(true, 'Mastering Studio Voice (-14 LUFS)...', 0.1);
    try {
      final out = await AiToolsService.enhanceStudioVoice(
        widget.activeVideoPath!,
        warmBass: _warmBass,
        crispTreble: _crispTreble,
        targetLufs: _targetLufs,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Studio voice mastered & loaded: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleKenBurns() async {
    if (_kenBurnsImagePath == null) return;
    widget.onStatusUpdate(true, 'Creating Ken Burns 1080p clip...', 0.15);
    try {
      final out = await AiToolsService.createKenBurnsVideo(
        _kenBurnsImagePath!,
        durationSec: _kenBurnsDuration,
        motion: _kenBurnsMotion,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Ken Burns clip added to timeline: ${p.basename(out)}', 1.0);
    } catch (e) {
      widget.onStatusUpdate(false, 'Error: $e', 0.0);
    }
  }

  Future<void> _handleChromaKey() async {
    if (widget.activeVideoPath == null || _greenScreenPath == null) return;
    widget.onStatusUpdate(true, 'Removing green screen background...', 0.1);
    try {
      final out = await AiToolsService.applyChromaKeyOverlay(
        widget.activeVideoPath!,
        _greenScreenPath!,
        keyColor: _chromaKeyColor,
        similarity: _chromaSimilarity,
        blend: _chromaBlend,
        startSec: double.tryParse(_chromaStartCtrl.text) ?? 0.0,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      widget.onVideoReady(out);
      widget.onStatusUpdate(
          false, 'Chroma Key applied & loaded: ${p.basename(out)}', 1.0);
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
        styledPopUp: _styledPopUpCaptions,
        primaryColor: _captionColorAss,
        fontSize: _captionFontSize.round(),
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      widget.onOutputReady(out);
      if (_burnCaptions) {
        widget.onVideoReady(out);
      }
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
      widget.onVideoReady(out);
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
        // 0A. AI Voice Noise Removal (Offline Neural RNNoise)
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

        // 0B. Studio Voice Enhancer (EQ + Compressor + -14 LUFS)
        _card(
          'Studio Voice Enhancer (Broadcast Master)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Rich Warm Bass Boost (140Hz)',
                    style: TextStyle(fontSize: 12)),
                value: _warmBass,
                activeColor: const Color(0xFF06B6D4),
                onChanged: busy ? null : (v) => setState(() => _warmBass = v),
              ),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: const Text('Crisp Vocal Clarity (4.5kHz)',
                    style: TextStyle(fontSize: 12)),
                value: _crispTreble,
                activeColor: const Color(0xFFA855F7),
                onChanged:
                    busy ? null : (v) => setState(() => _crispTreble = v),
              ),
              DropdownButtonFormField<double>(
                value: _targetLufs,
                decoration:
                    const InputDecoration(labelText: 'Loudness Normalization'),
                items: const [
                  DropdownMenuItem(
                      value: -14.0,
                      child: Text('-14 LUFS (YouTube / Reels Standard)')),
                  DropdownMenuItem(
                      value: -16.0, child: Text('-16 LUFS (Podcast / Soft)')),
                  DropdownMenuItem(
                      value: -12.0, child: Text('-12 LUFS (Extra Punchy)')),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() => _targetLufs = v ?? -14.0),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed:
                    (busy || !widget.hasVideos) ? null : _handleStudioVoice,
                icon: const Icon(Icons.mic_rounded, size: 16),
                label: const Text('Enhance Studio Voice'),
              ),
            ],
          ),
        ),

        // 0C. Ken Burns Image Animator (Photo to 1080p Clip)
        _card(
          'Ken Burns Photo Animator (Image to Video)',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final res = await FilePicker.platform
                            .pickFiles(type: FileType.image);
                        if (res != null && res.files.single.path != null) {
                          setState(() =>
                              _kenBurnsImagePath = res.files.single.path!);
                        }
                      },
                icon: const Icon(Icons.image_rounded, size: 15),
                label: Text(
                  _kenBurnsImagePath == null
                      ? 'Select Photo (JPG / PNG)'
                      : p.basename(_kenBurnsImagePath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: _kenBurnsMotion,
                decoration: const InputDecoration(labelText: 'Camera Motion'),
                items: const [
                  DropdownMenuItem(
                      value: 'zoom_in', child: Text('Smooth Zoom In')),
                  DropdownMenuItem(
                      value: 'zoom_out', child: Text('Smooth Zoom Out')),
                  DropdownMenuItem(
                      value: 'pan_right', child: Text('Cinematic Pan Right')),
                  DropdownMenuItem(
                      value: 'pan_left', child: Text('Cinematic Pan Left')),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() => _kenBurnsMotion = v ?? 'zoom_in'),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Clip Duration:', style: TextStyle(fontSize: 12)),
                  Text('${_kenBurnsDuration.toStringAsFixed(1)} sec',
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _kenBurnsDuration,
                min: 3.0,
                max: 15.0,
                divisions: 24,
                activeColor: const Color(0xFF06B6D4),
                onChanged:
                    busy ? null : (v) => setState(() => _kenBurnsDuration = v),
              ),
              ElevatedButton.icon(
                onPressed: (busy || _kenBurnsImagePath == null)
                    ? null
                    : _handleKenBurns,
                icon: const Icon(Icons.movie_filter_rounded, size: 16),
                label: const Text('Animate Photo to Timeline'),
              ),
            ],
          ),
        ),

        // 0D. Green Screen / Chroma Key
        _card(
          'Green Screen / Chroma Key Overlay',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final res = await FilePicker.platform
                            .pickFiles(type: FileType.media);
                        if (res != null && res.files.single.path != null) {
                          setState(
                              () => _greenScreenPath = res.files.single.path!);
                        }
                      },
                icon: const Icon(Icons.layers_clear_rounded, size: 15),
                label: Text(
                  _greenScreenPath == null
                      ? 'Select Green Screen Video/Image'
                      : p.basename(_greenScreenPath!),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _chromaKeyColor,
                      decoration: const InputDecoration(labelText: 'Key Color'),
                      items: const [
                        DropdownMenuItem(
                            value: '0x00FF00', child: Text('Green Screen')),
                        DropdownMenuItem(
                            value: '0x0000FF', child: Text('Blue Screen')),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => setState(
                              () => _chromaKeyColor = v ?? '0x00FF00'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _chromaStartCtrl,
                      keyboardType: TextInputType.number,
                      decoration:
                          const InputDecoration(labelText: 'Start (sec)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Color Tolerance (Similarity):',
                      style: TextStyle(fontSize: 12)),
                  Text(_chromaSimilarity.toStringAsFixed(2),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.greenAccent)),
                ],
              ),
              Slider(
                value: _chromaSimilarity,
                min: 0.05,
                max: 0.60,
                activeColor: Colors.greenAccent,
                onChanged:
                    busy ? null : (v) => setState(() => _chromaSimilarity = v),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Edge Softness (Blend):',
                      style: TextStyle(fontSize: 12)),
                  Text(_chromaBlend.toStringAsFixed(2),
                      style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF06B6D4))),
                ],
              ),
              Slider(
                value: _chromaBlend,
                min: 0.0,
                max: 0.30,
                activeColor: const Color(0xFF06B6D4),
                onChanged:
                    busy ? null : (v) => setState(() => _chromaBlend = v),
              ),
              ElevatedButton.icon(
                onPressed: (busy ||
                        !widget.hasVideos ||
                        _greenScreenPath == null)
                    ? null
                    : _handleChromaKey,
                icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: const Text('Apply Chroma Key'),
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

        // 3. whisper.cpp Auto Captions (Standard & Styled Pop-Up)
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
              if (_burnCaptions) ...[
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Styled Pop-Up Box & Bold Outline',
                      style: TextStyle(fontSize: 12)),
                  value: _styledPopUpCaptions,
                  activeColor: const Color(0xFF06B6D4),
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _styledPopUpCaptions = v),
                ),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _captionColorAss,
                        decoration:
                            const InputDecoration(labelText: 'Caption Color'),
                        items: const [
                          DropdownMenuItem(
                              value: '&H0000FFFF', child: Text('Yellow')),
                          DropdownMenuItem(
                              value: '&H00FFFF00', child: Text('Cyan')),
                          DropdownMenuItem(
                              value: '&H00FFFFFF', child: Text('White')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(
                                () => _captionColorAss = v ?? '&H0000FFFF'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Size: ${_captionFontSize.round()}',
                              style: const TextStyle(fontSize: 11)),
                          Slider(
                            value: _captionFontSize,
                            min: 18,
                            max: 36,
                            divisions: 18,
                            activeColor: const Color(0xFF06B6D4),
                            onChanged: busy
                                ? null
                                : (v) =>
                                    setState(() => _captionFontSize = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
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
