import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import '../services/audio_studio_service.dart';
import '../services/offline_ai_service.dart';
import 'color_picker_dialog.dart';

/// Unified Pro Audio Studio Panel (10 Studio Tools) for the Audio Tab:
/// 1) Voice Changer & Cinematic Voice FX (10 Presets)
/// 2) Reverb, Echo & Room Acoustics Studio (incl. Mosque / Tilawat Hall)
/// 3) AI Vocal & Music Stem Splitter (Reuses OfflineAiService UVR MDX-Net ONNX!)
/// 4) Built-In Royalty-Free BGM & Ambient Pad Generator (8 Styles)
/// 5) Direct Windows Microphone Live Voiceover Recorder (FFmpeg dshow)
/// 6) Independent Pitch (-12..+12 st) & Tempo (0.5x..2.0x) Shifter
/// 7) Pro Audio Fade-In/Out & Smooth Crossfade Joiner (2 Audio Files)
/// 8) Auto Beat Marker & Rhythm Detector (Reuses OfflineAiService)
/// 9) Podcast Auto-Leveler (dynaudnorm), De-Breath Gate & Silence Tightener
/// 10) Stereo Pan, Viral 8D Rotating Audio & Wide 3D Surround
class AudioStudioPanel extends StatefulWidget {
  final bool isProcessing;
  final String? activeVideoPath;
  final TimelineLayer? selectedAudioLayer;
  final double timelineDurationSec;
  final double currentPlayheadSec;
  final bool isPlaying;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(
    String outputPath, {
    required bool isAudioOnly,
    required bool replaceTarget,
    bool removeActiveVideoClip,
  }) onMediaProcessed;
  final Future<void> Function(
    String audioPath, {
    double? placeAtSec,
    bool enableAutoDucking,
  }) onBgmOrMicReady;
  final void Function(bool shouldPlay) onTogglePlaybackForMic;
  final void Function(
    List<TimelineMarker> markers, {
    String statusPrefix,
    bool replaceExistingBeatMarkers,
  }) onAddTimelineMarkers;
  final void Function(List<double> beatsSec, {bool addBeatFlash})
      onAutoCutVideoOnBeats;
  final void Function(List<double> beatsSec, int beatsPerCut)
      onAutoBeatSyncV1Clips;
  final void Function(String outputPath) onOutputReady;

  const AudioStudioPanel({
    super.key,
    required this.isProcessing,
    required this.activeVideoPath,
    required this.selectedAudioLayer,
    required this.timelineDurationSec,
    required this.currentPlayheadSec,
    required this.isPlaying,
    required this.onStatusUpdate,
    required this.onMediaProcessed,
    required this.onBgmOrMicReady,
    required this.onTogglePlaybackForMic,
    required this.onAddTimelineMarkers,
    required this.onAutoCutVideoOnBeats,
    required this.onAutoBeatSyncV1Clips,
    required this.onOutputReady,
  });

  @override
  State<AudioStudioPanel> createState() => _AudioStudioPanelState();
}

class _AudioStudioPanelState extends State<AudioStudioPanel> {
  String _category = 'all'; // all | voice | stems | edit | spatial
  bool _replaceTarget = true;

  // 1. Voice Changer
  String _voicePresetId = 'deep_narrator';

  // 2. Reverb / Echo
  String _reverbPresetId = 'mosque_hall';
  double _reverbWetMix = 0.55;

  // 3. Stem Splitter (OfflineAiService UVR MDX-Net)
  bool _applyStemToVideo = true;
  bool _downloadingStemModel = false;

  // 4. Built-in BGM Generator
  String _bgmPresetId = 'islamic_pad';
  int _bgmDurSec = 30; // 0 = Match Timeline
  bool _bgmAutoDuck = true;

  // 5. Microphone Voiceover Recorder
  List<String> _microphones = const [];
  String? _selectedMic;
  bool _loadingMics = false;
  bool _isRecordingMic = false;
  bool _playVideoWhileRec = true;
  double _micRecordStartSec = 0.0;
  int _micElapsedSec = 0;
  Timer? _micTimer;

  // 6. Pitch & Tempo
  double _pitchSemitones = 0.0;
  double _tempoSpeed = 1.0;

  // 7. Fades & Crossfade Joiner
  double _fadeInSec = 1.0;
  double _fadeOutSec = 1.5;
  String _fadeCurve = 'qsin';
  String? _crossfadeA;
  String? _crossfadeB;
  double _crossfadeSec = 3.0;

  // 8. Auto Beat Marker & Rhythm Detector
  double _beatSensitivity = 0.56;
  int _beatsPerCut = 2;
  bool _addBeatFlash = false;
  double? _detectedBpm;
  List<double> _detectedBeats = const [];

  // 9. Podcast Auto-Leveler
  bool _podAutoLevel = true;
  bool _podDeBreath = true;
  bool _podTrimDeadAir = false;

  // 10. Stereo Pan, 8D Audio & 3D Surround
  String _spatialMode = '8d_rotate'; // 8d_rotate | pan | wide_3d
  double _panValue = 0.0;
  double _rotateHz = 0.18;
  double _stereoWidth = 1.8;

  @override
  void initState() {
    super.initState();
    _refreshMicrophones();
  }

  @override
  void dispose() {
    _micTimer?.cancel();
    if (_isRecordingMic) {
      AudioStudioService.stopMicRecording();
    }
    super.dispose();
  }

  String? get _activeTargetPath {
    final selAud = widget.selectedAudioLayer;
    if (selAud != null &&
        selAud.type == 'audio' &&
        selAud.content.isNotEmpty &&
        File(selAud.content).existsSync()) {
      return selAud.content;
    }
    final vid = widget.activeVideoPath;
    if (vid != null && vid.isNotEmpty && File(vid).existsSync()) {
      return vid;
    }
    return null;
  }

  bool get _isTargetingAudioLayer {
    final selAud = widget.selectedAudioLayer;
    return selAud != null &&
        selAud.type == 'audio' &&
        selAud.content.isNotEmpty &&
        File(selAud.content).existsSync();
  }

  bool _isAudioPath(String path) {
    final ext = p.extension(path).toLowerCase();
    return const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac', '.opus', '.wma'}
        .contains(ext);
  }

  Future<void> _refreshMicrophones() async {
    if (_loadingMics) return;
    setState(() => _loadingMics = true);
    final list = await AudioStudioService.listWindowsMicrophones();
    if (!mounted) return;
    setState(() {
      _microphones = list;
      if (_selectedMic == null || !list.contains(_selectedMic)) {
        _selectedMic = list.isNotEmpty ? list.first : null;
      }
      _loadingMics = false;
    });
  }

  Future<void> _runAudioTask(
    String label,
    Future<String> Function() action, {
    bool? forceAudioOnly,
    bool? forceReplace,
    bool removeActiveVideoClip = false,
  }) async {
    if (widget.isProcessing || _isRecordingMic) return;
    widget.onStatusUpdate(true, '$label...', 0.08);
    try {
      final outPath = await action();
      if (!mounted) return;
      final isAud = forceAudioOnly ?? _isAudioPath(outPath);
      widget.onOutputReady(outPath);
      await widget.onMediaProcessed(
        outPath,
        isAudioOnly: isAud,
        replaceTarget: forceReplace ?? _replaceTarget,
        removeActiveVideoClip: removeActiveVideoClip,
      );
      widget.onStatusUpdate(
        false,
        '$label complete: ${p.basename(outPath)}',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString().replaceFirst('Exception: ', '');
      widget.onStatusUpdate(false, '$label: $msg', 0.0);
    }
  }

  Future<void> _downloadStemModel() async {
    if (widget.isProcessing || _downloadingStemModel) return;
    setState(() => _downloadingStemModel = true);
    widget.onStatusUpdate(
      true,
      'Downloading UVR MDX-Net Vocal/Music AI (~55 MB)...',
      0.05,
    );
    try {
      await OfflineAiService.downloadModel(
        'uvr_mdxnet_onnx',
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        'UVR MDX-Net Vocal/Music Stem AI Ready!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(false, 'Model download error: $e', 0.0);
    } finally {
      if (mounted) setState(() => _downloadingStemModel = false);
    }
  }

  Future<void> _runStemSeparation(String stemMode) async {
    final target = _activeTargetPath;
    if (target == null || widget.isProcessing || _isRecordingMic) return;
    final isVocals = stemMode == 'vocals';
    final label = isVocals
        ? 'AI Remove Music (Keep Vocals)'
        : 'AI Remove Vocals (Keep Music)';
    final isVideoTarget = !_isAudioPath(target);

    widget.onStatusUpdate(true, '$label...', 0.08);
    try {
      final res = await OfflineAiService.separateMusicStem(
        target,
        stemMode: stemMode,
        onProgress: (msg, prog) =>
            widget.onStatusUpdate(true, msg, (prog * 0.85).clamp(0.05, 0.85).toDouble()),
      );
      if (!mounted) return;

      if (isVideoTarget && _applyStemToVideo) {
        final muxed = await OfflineAiService.muxStemIntoVideo(
          target,
          res.outputPath,
          suffixTag: isVocals ? 'no_music' : 'no_vocals',
          onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
        );
        if (!mounted) return;
        widget.onOutputReady(muxed);
        await widget.onMediaProcessed(
          muxed,
          isAudioOnly: false,
          replaceTarget: _replaceTarget,
        );
        widget.onStatusUpdate(
          false,
          '$label (${res.engineUsed}) applied to video!',
          1.0,
        );
      } else {
        widget.onOutputReady(res.outputPath);
        await widget.onMediaProcessed(
          res.outputPath,
          isAudioOnly: true,
          replaceTarget: _isTargetingAudioLayer && _replaceTarget,
        );
        widget.onStatusUpdate(
          false,
          '$label (${res.engineUsed}) ready: ${p.basename(res.outputPath)}',
          1.0,
        );
      }
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        '$label failed: ${e.toString().replaceFirst("Exception: ", "")}',
        0.0,
      );
    }
  }

  Future<void> _toggleMicRecording() async {
    if (widget.isProcessing && !_isRecordingMic) return;
    if (_isRecordingMic) {
      _micTimer?.cancel();
      _micTimer = null;
      if (_playVideoWhileRec && widget.isPlaying) {
        widget.onTogglePlaybackForMic(false);
      }
      widget.onStatusUpdate(true, 'Finalizing microphone voiceover...', 0.75);
      final wavPath = await AudioStudioService.stopMicRecording();
      if (!mounted) return;
      setState(() {
        _isRecordingMic = false;
        _micElapsedSec = 0;
      });
      if (wavPath != null) {
        widget.onOutputReady(wavPath);
        await widget.onBgmOrMicReady(
          wavPath,
          placeAtSec: _micRecordStartSec,
          enableAutoDucking: false,
        );
        widget.onStatusUpdate(
          false,
          'Voiceover Recorded & Added to A2: ${p.basename(wavPath)}',
          1.0,
        );
      } else {
        widget.onStatusUpdate(
          false,
          'Mic recording stopped (no audio captured — check Windows Mic Privacy).',
          0.0,
        );
      }
      return;
    }

    final mic = _selectedMic;
    if (mic == null || mic.isEmpty) {
      widget.onStatusUpdate(
        false,
        'No microphone found. Click Refresh or check Windows Audio Devices.',
        0.0,
      );
      return;
    }

    try {
      _micRecordStartSec = widget.currentPlayheadSec;
      await AudioStudioService.startMicRecording(deviceName: mic);
      if (!mounted) return;
      setState(() {
        _isRecordingMic = true;
        _micElapsedSec = 0;
      });
      if (_playVideoWhileRec && !widget.isPlaying) {
        widget.onTogglePlaybackForMic(true);
      }
      widget.onStatusUpdate(
        false,
        'Recording Live Voiceover from "$mic"... Click Stop when done.',
        0.0,
      );
      _micTimer?.cancel();
      _micTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted && _isRecordingMic) {
          setState(() => _micElapsedSec++);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isRecordingMic = false);
      widget.onStatusUpdate(false, 'Could not start mic recording: $e', 0.0);
    }
  }

  Future<void> _scanAudioBeats() async {
    final target = _activeTargetPath;
    if (target == null || widget.isProcessing || _isRecordingMic) return;
    widget.onStatusUpdate(true, 'Scanning music rhythm & beats...', 0.12);
    try {
      final res = await OfflineAiService.detectAudioBeats(
        target,
        sensitivity: _beatSensitivity,
        onProgress: (msg, prog) => widget.onStatusUpdate(true, msg, prog),
      );
      if (!mounted) return;
      setState(() {
        _detectedBpm = res.bpm;
        _detectedBeats = res.beatsSec;
      });
      widget.onStatusUpdate(
        false,
        'Detected ${res.beatsSec.length} beats (${res.bpm.toStringAsFixed(1)} BPM)!',
        1.0,
      );
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(false, 'Beat detection failed: $e', 0.0);
    }
  }

  void _dropBeatMarkers() {
    if (_detectedBeats.isEmpty) return;
    final cadence = _beatsPerCut.clamp(1, 8);
    final markers = <TimelineMarker>[];
    int idx = 1;
    for (int i = 0; i < _detectedBeats.length; i += cadence) {
      markers.add(TimelineMarker(
        id: 'beat_${DateTime.now().microsecondsSinceEpoch}_$i',
        timeSec: _detectedBeats[i],
        label: 'Beat $idx',
        note: _detectedBpm != null
            ? '${_detectedBpm!.toStringAsFixed(0)} BPM'
            : 'Audio Beat',
        colorHex: '#06B6D4',
      ));
      idx++;
    }
    widget.onAddTimelineMarkers(
      markers,
      statusPrefix: 'Audio Beat Markers',
      replaceExistingBeatMarkers: true,
    );
  }

  Future<void> _pickCrossfadeFile(bool isFirst) async {
    final res = await FilePicker.platform.pickFiles(type: FileType.audio);
    final path = res?.files.single.path;
    if (path != null && mounted) {
      setState(() {
        if (isFirst) {
          _crossfadeA = path;
        } else {
          _crossfadeB = path;
        }
      });
    }
  }

  String _fmtSec(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  bool _showCat(String cat) => _category == 'all' || _category == cat;

  Widget _catChip(String id, String label) {
    final active = _category == id;
    return InkWell(
      onTap: () => setState(() => _category = id),
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFF06B6D4).withValues(alpha: 0.22)
              : const Color(0xFF141925),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: active
                ? const Color(0xFF06B6D4)
                : const Color(0xFF283148),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? const Color(0xFF67E8F9) : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _studioCard({
    required String badge,
    required String title,
    required IconData icon,
    required Color accent,
    required Widget child,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: StudioTheme.current.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: Icon(icon, size: 16, color: accent),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          children: [child],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetPath = _activeTargetPath;
    final hasTarget = targetPath != null;
    final busy = widget.isProcessing;
    final neuralReady = OfflineAiService.isNeuralStemReady;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header + Target Status Banner
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0F2032), Color(0xFF171E30)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: const Color(0xFF06B6D4).withValues(alpha: 0.45),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.graphic_eq_rounded,
                    size: 16,
                    color: Color(0xFF22D3EE),
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'PRO AUDIO STUDIO (10 TOOLS)',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  StudioCompactToggle(
                    label: 'Replace',
                    value: _replaceTarget,
                    onChanged: (v) => setState(() => _replaceTarget = v),
                    activeColor: const Color(0xFF06B6D4),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                children: [
                  Icon(
                    _isTargetingAudioLayer
                        ? Icons.audiotrack_rounded
                        : (hasTarget
                            ? Icons.movie_rounded
                            : Icons.info_outline_rounded),
                    size: 12,
                    color: hasTarget
                        ? const Color(0xFF34D399)
                        : Colors.amberAccent,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      hasTarget
                          ? (_isTargetingAudioLayer
                              ? 'Target Audio (${widget.selectedAudioLayer!.position.toUpperCase()}): ${p.basename(targetPath)}'
                              : 'Target Video (V1): ${p.basename(targetPath)}')
                          : 'Select an Audio Layer (A1/A2/A3) or Video Clip to edit audio',
                      style: TextStyle(
                        fontSize: 10,
                        color: hasTarget ? Colors.white70 : Colors.amberAccent,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  _catChip('all', 'All (10)'),
                  _catChip('voice', 'Voice FX'),
                  _catChip('stems', 'Stems & BGM'),
                  _catChip('edit', 'Mic & Edit'),
                  _catChip('spatial', 'Beats & 8D'),
                ],
              ),
            ],
          ),
        ),

        // AUDIO 1: VOICE CHANGER & CINEMATIC VOICE FX
        if (_showCat('voice'))
          _studioCard(
            badge: 'AUDIO 1',
            title: 'Voice Changer & Cinematic FX',
            icon: Icons.record_voice_over_rounded,
            accent: const Color(0xFFA855F7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _voicePresetId,
                  isDense: true,
                  dropdownColor: const Color(0xFF151A26),
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  items: AudioStudioService.voiceChangerPresets
                      .map((e) => DropdownMenuItem(
                            value: e.id,
                            child: Text(e.name, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: busy
                      ? null
                      : (v) =>
                          setState(() => _voicePresetId = v ?? 'deep_narrator'),
                ),
                const SizedBox(height: 4),
                Text(
                  AudioStudioService.voiceChangerPresets
                      .firstWhere((e) => e.id == _voicePresetId)
                      .desc,
                  style: const TextStyle(fontSize: 10, color: Colors.white60),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget)
                      ? null
                      : () => _runAudioTask(
                            'Voice Changer',
                            () => AudioStudioService.applyVoiceChanger(
                              targetPath,
                              presetId: _voicePresetId,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Applying Voice FX (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            ),
                          ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                  label: const Text('Apply Voice FX'),
                ),
              ],
            ),
          ),

        // AUDIO 2: REVERB, ECHO & ROOM ACOUSTICS STUDIO
        if (_showCat('voice'))
          _studioCard(
            badge: 'AUDIO 2',
            title: 'Reverb, Echo & Mosque Hall',
            icon: Icons.spatial_audio_rounded,
            accent: const Color(0xFF10B981),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _reverbPresetId,
                  isDense: true,
                  dropdownColor: const Color(0xFF151A26),
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  items: AudioStudioService.reverbPresets
                      .map((e) => DropdownMenuItem(
                            value: e.id,
                            child: Text(e.name, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: busy
                      ? null
                      : (v) =>
                          setState(() => _reverbPresetId = v ?? 'mosque_hall'),
                ),
                const SizedBox(height: 4),
                Text(
                  AudioStudioService.reverbPresets
                      .firstWhere((e) => e.id == _reverbPresetId)
                      .desc,
                  style: const TextStyle(fontSize: 10, color: Colors.white60),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    const Text(
                      'Reverb Mix',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _reverbWetMix,
                        min: 0.15,
                        max: 1.0,
                        divisions: 17,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _reverbWetMix = v),
                      ),
                    ),
                    Text(
                      '${(_reverbWetMix * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF34D399),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget)
                      ? null
                      : () => _runAudioTask(
                            'Reverb & Acoustics',
                            () => AudioStudioService.applyReverbOrEcho(
                              targetPath,
                              presetId: _reverbPresetId,
                              wetMix: _reverbWetMix,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Applying Acoustics (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            ),
                          ),
                  icon: const Icon(Icons.waves_rounded, size: 14),
                  label: const Text('Apply Room Acoustics'),
                ),
              ],
            ),
          ),

        // AUDIO 3: AI VOCAL & MUSIC STEM SPLITTER (REUSES OFFLINE AI UVR MDX-NET PLUGIN)
        if (_showCat('stems'))
          _studioCard(
            badge: 'AUDIO 3',
            title: 'AI Vocal & Music Stem Splitter',
            icon: Icons.call_split_rounded,
            accent: const Color(0xFFF59E0B),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: neuralReady
                        ? const Color(0xFF064E3B).withValues(alpha: 0.55)
                        : const Color(0xFF1F2937),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: neuralReady
                          ? const Color(0xFF10B981)
                          : const Color(0xFFF59E0B).withValues(alpha: 0.5),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        neuralReady
                            ? Icons.verified_rounded
                            : Icons.download_for_offline_rounded,
                        size: 13.5,
                        color: neuralReady
                            ? const Color(0xFF34D399)
                            : const Color(0xFFFBBF24),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          neuralReady
                              ? 'UVR MDX-Net Neural AI Plugin Ready (Offline)'
                              : 'Offline Mid/Side Ready (Optional UVR MDX-Net ~55 MB)',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (!neuralReady)
                        TextButton(
                          onPressed:
                              (busy || _downloadingStemModel) ? null : _downloadStemModel,
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            minimumSize: const Size(0, 24),
                          ),
                          child: const Text(
                            'Install AI',
                            style: TextStyle(fontSize: 10),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                StudioCompactToggle(
                  label: 'Apply Separated Stem Directly to Video',
                  value: _applyStemToVideo,
                  onChanged: (v) => setState(() => _applyStemToVideo = v),
                  activeColor: const Color(0xFFF59E0B),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy || !hasTarget)
                            ? null
                            : () => _runStemSeparation('vocals'),
                        icon: const Icon(Icons.mic_rounded, size: 13.5),
                        label: const Text(
                          'Keep Vocals',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy || !hasTarget)
                            ? null
                            : () => _runStemSeparation('instrumental'),
                        icon: const Icon(Icons.music_note_rounded, size: 13.5),
                        label: const Text(
                          'Keep Music',
                          style: TextStyle(fontSize: 10.5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (busy || widget.activeVideoPath == null)
                            ? null
                            : () => _runAudioTask(
                                  'Keep Video Only (Mute)',
                                  () => OfflineAiService.stripAudioFromVideo(
                                    widget.activeVideoPath!,
                                    onProgress: (m, pr) =>
                                        widget.onStatusUpdate(true, m, pr),
                                  ),
                                  forceAudioOnly: false,
                                ),
                        icon: const Icon(Icons.videocam_rounded, size: 13),
                        label: const Text(
                          'Video Only',
                          style: TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: (busy || widget.activeVideoPath == null)
                            ? null
                            : () => _runAudioTask(
                                  'Keep Audio Only (Extract)',
                                  () => OfflineAiService.stripVideoKeepAudio(
                                    widget.activeVideoPath!,
                                    onProgress: (m, pr) =>
                                        widget.onStatusUpdate(true, m, pr),
                                  ),
                                  forceAudioOnly: true,
                                  forceReplace: false,
                                ),
                        icon: const Icon(Icons.audiotrack_rounded, size: 13),
                        label: const Text(
                          'Audio Only',
                          style: TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // AUDIO 4: BUILT-IN ROYALTY-FREE BGM & AMBIENT GENERATOR
        if (_showCat('stems'))
          _studioCard(
            badge: 'AUDIO 4',
            title: 'Copyright-Free BGM Generator',
            icon: Icons.library_music_rounded,
            accent: const Color(0xFF3B82F6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _bgmPresetId,
                  isDense: true,
                  dropdownColor: const Color(0xFF151A26),
                  style: const TextStyle(fontSize: 11.5, color: Colors.white),
                  items: AudioStudioService.bgmPresets
                      .map((e) => DropdownMenuItem(
                            value: e.id,
                            child: Text(e.name, overflow: TextOverflow.ellipsis),
                          ))
                      .toList(),
                  onChanged: busy
                      ? null
                      : (v) =>
                          setState(() => _bgmPresetId = v ?? 'islamic_pad'),
                ),
                const SizedBox(height: 4),
                Text(
                  AudioStudioService.bgmPresets
                      .firstWhere((e) => e.id == _bgmPresetId)
                      .desc,
                  style: const TextStyle(fontSize: 10, color: Colors.white60),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final d in [15, 30, 60, 0])
                      ChoiceChip(
                        label: Text(
                          d == 0 ? 'Match Timeline' : '${d}s',
                          style: const TextStyle(fontSize: 10),
                        ),
                        selected: _bgmDurSec == d,
                        onSelected: busy
                            ? null
                            : (_) => setState(() => _bgmDurSec = d),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                StudioCompactToggle(
                  label: 'Enable Auto-Ducking under Dialogue',
                  value: _bgmAutoDuck,
                  onChanged: (v) => setState(() => _bgmAutoDuck = v),
                  activeColor: const Color(0xFF3B82F6),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final dur = _bgmDurSec == 0
                              ? math.max<double>(
                                  10.0,
                                  widget.timelineDurationSec,
                                )
                              : _bgmDurSec.toDouble();
                          widget.onStatusUpdate(
                            true,
                            'Generating Copyright-Free BGM (${dur.round()}s)...',
                            0.1,
                          );
                          try {
                            final outPath =
                                await AudioStudioService.generateBuiltInBgm(
                              presetId: _bgmPresetId,
                              durationSec: dur,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Generating BGM (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            );
                            if (!mounted) return;
                            widget.onOutputReady(outPath);
                            await widget.onBgmOrMicReady(
                              outPath,
                              placeAtSec: widget.currentPlayheadSec,
                              enableAutoDucking: _bgmAutoDuck,
                            );
                            widget.onStatusUpdate(
                              false,
                              'BGM Added to A2: ${p.basename(outPath)}',
                              1.0,
                            );
                          } catch (e) {
                            if (!mounted) return;
                            widget.onStatusUpdate(
                              false,
                              'BGM Error: ${e.toString().replaceFirst("Exception: ", "")}',
                              0.0,
                            );
                          }
                        },
                  icon: const Icon(Icons.music_note_rounded, size: 14),
                  label: const Text('Generate & Add to A2'),
                ),
              ],
            ),
          ),

        // AUDIO 5: DIRECT MICROPHONE LIVE VOICEOVER RECORDER
        if (_showCat('edit'))
          _studioCard(
            badge: 'AUDIO 5',
            title: 'Live Microphone Voiceover Recorder',
            icon: Icons.mic_rounded,
            accent: const Color(0xFFEF4444),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _selectedMic,
                        isDense: true,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF151A26),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                        ),
                        hint: Text(
                          _loadingMics
                              ? 'Scanning mics...'
                              : 'No microphone found',
                          style: const TextStyle(
                            fontSize: 10.5,
                            color: Colors.white54,
                          ),
                        ),
                        items: _microphones
                            .map((m) => DropdownMenuItem(
                                  value: m,
                                  child: Text(
                                    m,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ))
                            .toList(),
                        onChanged: (_isRecordingMic || busy)
                            ? null
                            : (v) => setState(() => _selectedMic = v),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Refresh Microphones',
                      onPressed:
                          (_isRecordingMic || _loadingMics) ? null : _refreshMicrophones,
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                StudioCompactToggle(
                  label: 'Play Video While Recording',
                  value: _playVideoWhileRec,
                  onChanged: (v) => setState(() => _playVideoWhileRec = v),
                  activeColor: const Color(0xFFEF4444),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy && !_isRecordingMic)
                      ? null
                      : _toggleMicRecording,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isRecordingMic
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF991B1B),
                  ),
                  icon: Icon(
                    _isRecordingMic
                        ? Icons.stop_circle_rounded
                        : Icons.fiber_manual_record_rounded,
                    size: 15,
                  ),
                  label: Text(
                    _isRecordingMic
                        ? 'Stop & Add to A2 (${_fmtSec(_micElapsedSec)})'
                        : 'Record Voiceover at Playhead',
                  ),
                ),
              ],
            ),
          ),

        // AUDIO 6: INDEPENDENT PITCH & TEMPO SHIFTER
        if (_showCat('edit'))
          _studioCard(
            badge: 'AUDIO 6',
            title: 'Independent Pitch & Tempo Shifter',
            icon: Icons.tune_rounded,
            accent: const Color(0xFF06B6D4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text(
                      'Pitch',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _pitchSemitones,
                        min: -12.0,
                        max: 12.0,
                        divisions: 48,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _pitchSemitones = v),
                      ),
                    ),
                    Text(
                      '${_pitchSemitones >= 0 ? "+" : ""}${_pitchSemitones.toStringAsFixed(1)} st',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF67E8F9),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Tempo',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _tempoSpeed,
                        min: 0.5,
                        max: 2.0,
                        divisions: 30,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _tempoSpeed = v),
                      ),
                    ),
                    Text(
                      '${_tempoSpeed.toStringAsFixed(2)}x',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF67E8F9),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                                _pitchSemitones = 0.0;
                                _tempoSpeed = 1.0;
                              }),
                      child: const Text('Reset', style: TextStyle(fontSize: 10.5)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy || !hasTarget)
                            ? null
                            : () => _runAudioTask(
                                  'Pitch & Tempo',
                                  () => AudioStudioService.applyPitchAndTempo(
                                    targetPath,
                                    semitones: _pitchSemitones,
                                    tempo: _tempoSpeed,
                                    onProgress: (pr) => widget.onStatusUpdate(
                                      true,
                                      'Shifting Pitch/Tempo (${(pr * 100).round()}%)...',
                                      pr,
                                    ),
                                    onStatus: (m) =>
                                        widget.onStatusUpdate(true, m, 0.1),
                                  ),
                                ),
                        icon: const Icon(Icons.check_rounded, size: 14),
                        label: const Text('Apply Pitch & Tempo'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // AUDIO 7: PRO AUDIO FADES & SMOOTH CROSSFADE JOINER
        if (_showCat('edit'))
          _studioCard(
            badge: 'AUDIO 7',
            title: 'Audio Fades & Crossfade Joiner',
            icon: Icons.trending_up_rounded,
            accent: const Color(0xFFEC4899),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text(
                      'Fade In',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _fadeInSec,
                        min: 0.0,
                        max: 10.0,
                        divisions: 20,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _fadeInSec = v),
                      ),
                    ),
                    Text(
                      '${_fadeInSec.toStringAsFixed(1)}s',
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Fade Out',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _fadeOutSec,
                        min: 0.0,
                        max: 10.0,
                        divisions: 20,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _fadeOutSec = v),
                      ),
                    ),
                    Text(
                      '${_fadeOutSec.toStringAsFixed(1)}s',
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    ),
                  ],
                ),
                DropdownButtonFormField<String>(
                  value: _fadeCurve,
                  isDense: true,
                  dropdownColor: const Color(0xFF151A26),
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  items: const [
                    DropdownMenuItem(value: 'qsin', child: Text('Smooth Sine Curve (Pro)')),
                    DropdownMenuItem(value: 'tri', child: Text('Linear Fade Curve')),
                    DropdownMenuItem(value: 'exp', child: Text('Exponential Curve')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _fadeCurve = v ?? 'qsin'),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget)
                      ? null
                      : () => _runAudioTask(
                            'Audio Fades',
                            () => AudioStudioService.applyAudioFades(
                              targetPath,
                              fadeInSec: _fadeInSec,
                              fadeOutSec: _fadeOutSec,
                              curve: _fadeCurve,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Applying Fades (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            ),
                          ),
                  icon: const Icon(Icons.graphic_eq_rounded, size: 14),
                  label: const Text('Apply Fade-In / Fade-Out'),
                ),
                const Divider(height: 14, color: Color(0xFF283148)),
                const Text(
                  'Smooth Crossfade Joiner (2 Audio Tracks)',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFF472B6),
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy ? null : () => _pickCrossfadeFile(true),
                        child: Text(
                          _crossfadeA == null
                              ? 'Pick Track 1'
                              : p.basename(_crossfadeA!),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: busy ? null : () => _pickCrossfadeFile(false),
                        child: Text(
                          _crossfadeB == null
                              ? 'Pick Track 2'
                              : p.basename(_crossfadeB!),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Overlap',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _crossfadeSec,
                        min: 0.5,
                        max: 8.0,
                        divisions: 15,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _crossfadeSec = v),
                      ),
                    ),
                    Text(
                      '${_crossfadeSec.toStringAsFixed(1)}s',
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    ),
                  ],
                ),
                ElevatedButton.icon(
                  onPressed: (busy || _crossfadeA == null || _crossfadeB == null)
                      ? null
                      : () async {
                          widget.onStatusUpdate(
                            true,
                            'Crossfading two audio tracks...',
                            0.1,
                          );
                          try {
                            final outPath =
                                await AudioStudioService.crossfadeTwoAudioFiles(
                              _crossfadeA!,
                              _crossfadeB!,
                              crossfadeSec: _crossfadeSec,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Joining audio (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            );
                            if (!mounted) return;
                            widget.onOutputReady(outPath);
                            await widget.onBgmOrMicReady(
                              outPath,
                              placeAtSec: widget.currentPlayheadSec,
                              enableAutoDucking: false,
                            );
                            widget.onStatusUpdate(
                              false,
                              'Crossfaded Audio Added to A2: ${p.basename(outPath)}',
                              1.0,
                            );
                          } catch (e) {
                            if (!mounted) return;
                            widget.onStatusUpdate(
                              false,
                              'Crossfade Error: ${e.toString().replaceFirst("Exception: ", "")}',
                              0.0,
                            );
                          }
                        },
                  icon: const Icon(Icons.merge_type_rounded, size: 14),
                  label: const Text('Join Tracks with Crossfade -> A2'),
                ),
              ],
            ),
          ),

        // AUDIO 8: AUTO BEAT MARKER & RHYTHM DETECTOR
        if (_showCat('spatial'))
          _studioCard(
            badge: 'AUDIO 8',
            title: 'Auto Beat Marker & Rhythm Sync',
            icon: Icons.bolt_rounded,
            accent: const Color(0xFF06B6D4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text(
                      'Sensitivity',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    Expanded(
                      child: Slider(
                        value: _beatSensitivity,
                        min: 0.25,
                        max: 0.85,
                        divisions: 12,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _beatSensitivity = v),
                      ),
                    ),
                    Text(
                      '${(_beatSensitivity * 100).round()}%',
                      style: const TextStyle(fontSize: 10.5, color: Colors.white),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text(
                      'Cadence:',
                      style: TextStyle(fontSize: 10.5, color: Colors.white70),
                    ),
                    const SizedBox(width: 6),
                    for (final b in [1, 2, 4, 8])
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: ChoiceChip(
                          label: Text(
                            '${b}B',
                            style: const TextStyle(fontSize: 10),
                          ),
                          selected: _beatsPerCut == b,
                          onSelected: busy
                              ? null
                              : (_) => setState(() => _beatsPerCut = b),
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                  ],
                ),
                StudioCompactToggle(
                  label: 'Add Beat Flash on Auto-Cut',
                  value: _addBeatFlash,
                  onChanged: (v) => setState(() => _addBeatFlash = v),
                  activeColor: const Color(0xFF06B6D4),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget) ? null : _scanAudioBeats,
                  icon: const Icon(Icons.radar_rounded, size: 14),
                  label: const Text('Scan Rhythm & Detect Beats'),
                ),
                if (_detectedBeats.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0E2936),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      'Found ${_detectedBeats.length} beats • ${(_detectedBpm ?? 0).toStringAsFixed(1)} BPM',
                      style: const TextStyle(
                        fontSize: 10.5,
                        color: Color(0xFF67E8F9),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy ? null : _dropBeatMarkers,
                        icon: const Icon(Icons.bookmark_add_rounded, size: 13),
                        label: const Text('Drop Markers', style: TextStyle(fontSize: 10)),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                final filtered = <double>[];
                                for (int i = 0;
                                    i < _detectedBeats.length;
                                    i += _beatsPerCut) {
                                  filtered.add(_detectedBeats[i]);
                                }
                                widget.onAutoCutVideoOnBeats(
                                  filtered,
                                  addBeatFlash: _addBeatFlash,
                                );
                              },
                        icon: const Icon(Icons.content_cut_rounded, size: 13),
                        label: const Text('Auto-Cut V1', style: TextStyle(fontSize: 10)),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => widget.onAutoBeatSyncV1Clips(
                                  _detectedBeats,
                                  _beatsPerCut,
                                ),
                        icon: const Icon(Icons.sync_rounded, size: 13),
                        label: const Text('Beat-Sync Clips', style: TextStyle(fontSize: 10)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

        // AUDIO 9: PODCAST AUTO-LEVELER, DE-BREATH GATE & SILENCE TIGHTENER
        if (_showCat('voice'))
          _studioCard(
            badge: 'AUDIO 9',
            title: 'Podcast Auto-Leveler & De-Breath',
            icon: Icons.podcasts_rounded,
            accent: const Color(0xFF14B8A6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                StudioCompactToggle(
                  label: 'Dynamic Speech Auto-Leveler (dynaudnorm)',
                  value: _podAutoLevel,
                  onChanged: (v) => setState(() => _podAutoLevel = v),
                  activeColor: const Color(0xFF14B8A6),
                ),
                const SizedBox(height: 4),
                StudioCompactToggle(
                  label: 'De-Breath & Room Noise Gate',
                  value: _podDeBreath,
                  onChanged: (v) => setState(() => _podDeBreath = v),
                  activeColor: const Color(0xFF14B8A6),
                ),
                const SizedBox(height: 4),
                StudioCompactToggle(
                  label: 'Trim Long Dead-Air (>0.8s, Audio Files)',
                  value: _podTrimDeadAir,
                  onChanged: (v) => setState(() => _podTrimDeadAir = v),
                  activeColor: const Color(0xFF14B8A6),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget)
                      ? null
                      : () => _runAudioTask(
                            'Podcast Broadcast Leveler',
                            () => AudioStudioService.applyPodcastAutoLeveler(
                              targetPath,
                              autoLevel: _podAutoLevel,
                              deBreathGate: _podDeBreath,
                              trimDeadAir: _podTrimDeadAir,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Leveling Podcast Audio (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            ),
                          ),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                  label: const Text('Apply Broadcast Polish (-14 LUFS)'),
                ),
              ],
            ),
          ),

        // AUDIO 10: STEREO PAN, VIRAL 8D ROTATING AUDIO & 3D WIDE SURROUND
        if (_showCat('spatial'))
          _studioCard(
            badge: 'AUDIO 10',
            title: '8D Rotating Audio, Stereo Pan & 3D',
            icon: Icons.headphones_rounded,
            accent: const Color(0xFF8B5CF6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      label: const Text('8D Rotating', style: TextStyle(fontSize: 10)),
                      selected: _spatialMode == '8d_rotate',
                      onSelected: busy
                          ? null
                          : (_) => setState(() => _spatialMode = '8d_rotate'),
                      visualDensity: VisualDensity.compact,
                    ),
                    ChoiceChip(
                      label: const Text('Stereo Pan', style: TextStyle(fontSize: 10)),
                      selected: _spatialMode == 'pan',
                      onSelected: busy
                          ? null
                          : (_) => setState(() => _spatialMode = 'pan'),
                      visualDensity: VisualDensity.compact,
                    ),
                    ChoiceChip(
                      label: const Text('3D Wide', style: TextStyle(fontSize: 10)),
                      selected: _spatialMode == 'wide_3d',
                      onSelected: busy
                          ? null
                          : (_) => setState(() => _spatialMode = 'wide_3d'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                if (_spatialMode == '8d_rotate')
                  Row(
                    children: [
                      const Text(
                        '8D Speed',
                        style: TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                      Expanded(
                        child: Slider(
                          value: _rotateHz,
                          min: 0.08,
                          max: 0.60,
                          divisions: 26,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => _rotateHz = v),
                        ),
                      ),
                      Text(
                        '${_rotateHz.toStringAsFixed(2)} Hz',
                        style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      ),
                    ],
                  )
                else if (_spatialMode == 'pan')
                  Row(
                    children: [
                      const Text(
                        'L / R Pan',
                        style: TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                      Expanded(
                        child: Slider(
                          value: _panValue,
                          min: -1.0,
                          max: 1.0,
                          divisions: 20,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => _panValue = v),
                        ),
                      ),
                      Text(
                        _panValue.abs() < 0.05
                            ? 'Center'
                            : (_panValue < 0
                                ? 'L ${(_panValue.abs() * 100).round()}%'
                                : 'R ${(_panValue * 100).round()}%'),
                        style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      ),
                    ],
                  )
                else
                  Row(
                    children: [
                      const Text(
                        '3D Width',
                        style: TextStyle(fontSize: 10.5, color: Colors.white70),
                      ),
                      Expanded(
                        child: Slider(
                          value: _stereoWidth,
                          min: 1.0,
                          max: 2.8,
                          divisions: 18,
                          onChanged: busy
                              ? null
                              : (v) => setState(() => _stereoWidth = v),
                        ),
                      ),
                      Text(
                        '${_stereoWidth.toStringAsFixed(1)}x',
                        style: const TextStyle(fontSize: 10.5, color: Colors.white),
                      ),
                    ],
                  ),
                ElevatedButton.icon(
                  onPressed: (busy || !hasTarget)
                      ? null
                      : () => _runAudioTask(
                            '8D / Spatial Audio FX',
                            () => AudioStudioService.applyStereoAnd8dAudio(
                              targetPath,
                              mode: _spatialMode,
                              panValue: _panValue,
                              rotateSpeedHz: _rotateHz,
                              stereoWidth: _stereoWidth,
                              onProgress: (pr) => widget.onStatusUpdate(
                                true,
                                'Rendering Spatial Audio (${(pr * 100).round()}%)...',
                                pr,
                              ),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.1),
                            ),
                          ),
                  icon: const Icon(Icons.surround_sound_rounded, size: 14),
                  label: const Text('Apply 8D / Spatial Audio'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
