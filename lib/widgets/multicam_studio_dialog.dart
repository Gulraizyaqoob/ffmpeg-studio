import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ai_tools_service.dart';
import '../services/ffmpeg_service.dart';
import 'color_picker_dialog.dart';

/// Represents one camera angle (Cam 1 .. Cam 4) + optional dedicated Speaker Mic track
class MultiCamCameraSource {
  final String id;
  String label;
  final String videoPath;
  double offsetSec; // Timeline start offset after audio sync (>= 0.0)
  double durationSec;
  String? micPath; // Optional separate speaker audio track (XLR / Lapel Mic!)
  double micOffsetSec; // Synced offset of the linked speaker mic track
  bool isWideShot;
  final Color accentColor;

  MultiCamCameraSource({
    required this.id,
    required this.label,
    required this.videoPath,
    this.offsetSec = 0.0,
    this.durationSec = 10.0,
    this.micPath,
    this.micOffsetSec = 0.0,
    this.isWideShot = false,
    required this.accentColor,
  });
}

/// One camera angle cut segment on the Multi-Cam timeline
class MultiCamCutSegment {
  double startSec;
  double endSec;
  int cameraIndex; // 0 .. cameras.length - 1
  String reason;

  MultiCamCutSegment({
    required this.startSec,
    required this.endSec,
    required this.cameraIndex,
    this.reason = '',
  });

  double get durationSec => (endSec - startSec).clamp(0.0, 99999.0);
}

/// Result returned to HomeScreen when the user clicks "Apply to Timeline"
class MultiCamApplyResult {
  final String applyMode; // 'v1_cuts' or 'stacked_layers'
  final List<MultiCamCameraSource> cameras;
  final List<MultiCamCutSegment> cuts;
  final String? masterAudioPath;
  final double masterAudioOffsetSec;
  final double totalDurationSec;
  final bool continuousAudioBed;

  const MultiCamApplyResult({
    required this.applyMode,
    required this.cameras,
    required this.cuts,
    this.masterAudioPath,
    this.masterAudioOffsetSec = 0.0,
    required this.totalDurationSec,
    this.continuousAudioBed = true,
  });
}

/// Opens the Lag-Free AI Multi-Camera Podcast Studio
/// (2-4 Cameras + Per-Camera Mic Linking + Offline Hybrid Mic+Face AI + Gemini Vision AI Director)
Future<MultiCamApplyResult?> showMultiCamStudioDialog(
  BuildContext context, {
  List<String> availableProjectVideos = const [],
  List<String> availableProjectAudios = const [],
}) {
  return showDialog<MultiCamApplyResult?>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => _MultiCamStudioDialog(
      availableProjectVideos: availableProjectVideos,
      availableProjectAudios: availableProjectAudios,
    ),
  );
}

class _MultiCamStudioDialog extends StatefulWidget {
  final List<String> availableProjectVideos;
  final List<String> availableProjectAudios;

  const _MultiCamStudioDialog({
    required this.availableProjectVideos,
    required this.availableProjectAudios,
  });

  @override
  State<_MultiCamStudioDialog> createState() => _MultiCamStudioDialogState();
}

class _MultiCamStudioDialogState extends State<_MultiCamStudioDialog> {
  static const List<Color> _camColors = [
    Color(0xFF06B6D4), // Cam 1: Cyan
    Color(0xFFA855F7), // Cam 2: Purple
    Color(0xFF22C55E), // Cam 3: Green
    Color(0xFFF59E0B), // Cam 4: Amber
  ];

  final List<MultiCamCameraSource> _cameras = [];
  final List<MultiCamCutSegment> _cuts = [];

  String? _masterAudioPath;
  double _masterAudioOffsetSec = 0.0;
  bool _autoWaveformSync = true;
  bool _continuousAudioBed = true;

  // AI Podcast Director Mode: 'hybrid' (Offline Mic+Face), 'audio' (Offline Mic Only), 'gemini' (Gemini Vision AI)
  String _aiDirectorMode = 'hybrid';
  double _aiMinHoldSec = 2.5;
  double _aiSensitivity = 0.58;
  late final TextEditingController _geminiKeyCtrl =
      TextEditingController(text: AiToolsService.geminiApiKey);

  // Lag-Free Single-Stream Grid Preview Proxy Player
  late final Player _gridPlayer = Player();
  late final VideoController _gridVideoCtrl = VideoController(_gridPlayer);
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _playSub;
  StreamSubscription<Duration>? _durSub;

  String? _gridProxyPath;
  double _totalDurationSec = 0.0;
  double _currentSec = 0.0;
  bool _isPlaying = false;
  int _liveActiveCamIdx = 0;

  bool _isBusy = false;
  double _busyProgress = 0.0;
  String _statusText =
      'Import 2–4 camera angles (+ optional Speaker Mics), then click Sync & Build Grid.';

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_handleKey);

    _posSub = _gridPlayer.stream.position.listen((pos) {
      if (!mounted) return;
      final sec = pos.inMilliseconds / 1000.0;
      setState(() {
        _currentSec = sec;
        _liveActiveCamIdx = _cameraIndexAt(sec);
      });
    });
    _playSub = _gridPlayer.stream.playing.listen((playing) {
      if (mounted) setState(() => _isPlaying = playing);
    });
    _durSub = _gridPlayer.stream.duration.listen((dur) {
      if (!mounted) return;
      final dSec = dur.inMilliseconds / 1000.0;
      if (dSec > 0.2 && (_totalDurationSec < 0.2 || dSec > _totalDurationSec)) {
        setState(() => _totalDurationSec = dSec);
      }
    });

    if (widget.availableProjectVideos.length >= 2) {
      _loadPathsAsCameras(
        widget.availableProjectVideos.take(4).toList(),
        silent: true,
      );
    }
    if (widget.availableProjectAudios.isNotEmpty) {
      _masterAudioPath = widget.availableProjectAudios.first;
    }
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleKey);
    _posSub?.cancel();
    _playSub?.cancel();
    _durSub?.cancel();
    _geminiKeyCtrl.dispose();
    _gridPlayer.dispose();
    super.dispose();
  }

  bool _isTypingInTextField() {
    final primaryFocus = FocusManager.instance.primaryFocus;
    if (primaryFocus == null || primaryFocus.context == null) return false;
    if (primaryFocus.context!.widget is EditableText) return true;
    bool editing = false;
    primaryFocus.context!.visitAncestorElements((el) {
      if (el.widget is EditableText) {
        editing = true;
        return false;
      }
      return true;
    });
    return editing;
  }

  bool _handleKey(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent || _isBusy) return false;
    if (_isTypingInTextField()) return false;
    if (_gridProxyPath == null || _cameras.length < 2) return false;

    if (event.logicalKey == LogicalKeyboardKey.space) {
      _togglePlay();
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _seekTo((_currentSec - 1.0).clamp(0.0, _totalDurationSec).toDouble());
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _seekTo((_currentSec + 1.0).clamp(0.0, _totalDurationSec).toDouble());
      return true;
    }

    int? camKey;
    if (event.logicalKey == LogicalKeyboardKey.digit1 ||
        event.logicalKey == LogicalKeyboardKey.numpad1) {
      camKey = 0;
    } else if (event.logicalKey == LogicalKeyboardKey.digit2 ||
        event.logicalKey == LogicalKeyboardKey.numpad2) {
      camKey = 1;
    } else if (event.logicalKey == LogicalKeyboardKey.digit3 ||
        event.logicalKey == LogicalKeyboardKey.numpad3) {
      camKey = 2;
    } else if (event.logicalKey == LogicalKeyboardKey.digit4 ||
        event.logicalKey == LogicalKeyboardKey.numpad4) {
      camKey = 3;
    }

    if (camKey != null && camKey < _cameras.length) {
      _recordLiveCameraSwitch(camKey);
      return true;
    }
    return false;
  }

  Future<void> _pickCameraVideos() async {
    if (_isBusy || _cameras.length >= 4) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select 2 to 4 Camera Angle Videos',
      allowMultiple: true,
      type: FileType.video,
    );
    if (res == null) return;
    final paths = res.paths.whereType<String>().toList();
    await _loadPathsAsCameras(paths);
  }

  Future<void> _loadPathsAsCameras(
    List<String> paths, {
    bool silent = false,
  }) async {
    for (final path in paths) {
      if (_cameras.length >= 4) break;
      if (!File(path).existsSync()) continue;
      if (_cameras.any((c) => c.videoPath == path)) continue;
      final dur = await ClipService.probeDurationSec(path);
      if (!mounted) return;
      final idx = _cameras.length;
      setState(() {
        _cameras.add(MultiCamCameraSource(
          id: 'cam_${idx + 1}_${DateTime.now().microsecondsSinceEpoch}',
          label: 'CAM ${idx + 1}',
          videoPath: path,
          offsetSec: 0.0,
          durationSec: dur > 0.2 ? dur : 5.0,
          accentColor: _camColors[idx % _camColors.length],
        ));
        _gridProxyPath = null;
        _cuts.clear();
        if (!silent) {
          _statusText =
              'Added ${_cameras.length} camera(s). Optionally link a Speaker Mic per camera, then click Sync & Build Grid!';
        }
      });
    }
  }

  Future<void> _pickCameraMic(int camIndex) async {
    if (_isBusy || camIndex < 0 || camIndex >= _cameras.length) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Link Dedicated Speaker Mic Audio for ${_cameras[camIndex].label}',
      type: FileType.audio,
    );
    final pth = res?.files.single.path;
    if (pth != null && File(pth).existsSync() && mounted) {
      setState(() {
        _cameras[camIndex].micPath = pth;
        _cameras[camIndex].micOffsetSec = _cameras[camIndex].offsetSec;
        _gridProxyPath = null;
        _statusText =
            'Linked Mic "${p.basename(pth)}" to ${_cameras[camIndex].label} (AI will track this mic cleanly!)';
      });
    }
  }

  Future<void> _pickMasterAudio() async {
    if (_isBusy) return;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: 'Select Master Podcast Audio Track (Optional)',
      type: FileType.audio,
    );
    final pth = res?.files.single.path;
    if (pth != null && File(pth).existsSync() && mounted) {
      setState(() {
        _masterAudioPath = pth;
        _gridProxyPath = null;
        _statusText = 'Master Audio set: ${p.basename(pth)}';
      });
    }
  }

  /// Step 1 Engine: Auto-Syncs all 2-4 cameras + linked Speaker Mics via Waveform Cross-Correlation
  /// AND builds ONE lightweight 720p Multi-Cam Grid Preview video so Playhead NEVER lags!
  Future<void> _syncAndBuildGrid() async {
    if (_isBusy || _cameras.length < 2) return;
    await _gridPlayer.pause();

    setState(() {
      _isBusy = true;
      _busyProgress = 0.05;
      _statusText = _autoWaveformSync
          ? 'Step 1/2: Auto-Syncing ${_cameras.length} camera & mic waveforms...'
          : 'Step 1/2: Preparing ${_cameras.length} cameras...';
    });

    try {
      final rawOffsets = List<double>.filled(_cameras.length, 0.0);
      final rawMicOffsets = List<double>.filled(_cameras.length, 0.0);
      double rawMasterOffset = 0.0;

      if (_autoWaveformSync) {
        final refPath = _cameras.first.videoPath;
        for (int i = 1; i < _cameras.length; i++) {
          if (!mounted) return;
          setState(() {
            _statusText =
                'Syncing CAM ${i + 1} waveform against CAM 1 ($i/${_cameras.length - 1})...';
            _busyProgress =
                (0.06 + (i / _cameras.length) * 0.22).clamp(0.06, 0.28);
          });
          final syncRes = await FFmpegService.findAudioSyncOffsetSec(
            refPath,
            _cameras[i].videoPath,
          );
          rawOffsets[i] = (syncRes.hasReferenceAudio &&
                  syncRes.hasTargetAudio &&
                  syncRes.confidence >= 0.14)
              ? syncRes.offsetSec
              : 0.0;
        }

        // Sync any per-camera linked external Speaker Mics too!
        for (int i = 0; i < _cameras.length; i++) {
          final mp = _cameras[i].micPath;
          if (mp != null && mp.isNotEmpty && File(mp).existsSync()) {
            if (!mounted) return;
            setState(() {
              _statusText = 'Syncing ${_cameras[i].label} Speaker Mic...';
              _busyProgress = 0.30;
            });
            final micSync = await FFmpegService.findAudioSyncOffsetSec(
              refPath,
              mp,
            );
            rawMicOffsets[i] = (micSync.hasReferenceAudio &&
                    micSync.hasTargetAudio &&
                    micSync.confidence >= 0.14)
                ? micSync.offsetSec
                : rawOffsets[i];
          } else {
            rawMicOffsets[i] = rawOffsets[i];
          }
        }

        if (_masterAudioPath != null && File(_masterAudioPath!).existsSync()) {
          final mSync = await FFmpegService.findAudioSyncOffsetSec(
            refPath,
            _masterAudioPath!,
          );
          if (mSync.hasReferenceAudio &&
              mSync.hasTargetAudio &&
              mSync.confidence >= 0.14) {
            rawMasterOffset = mSync.offsetSec;
          }
        }
      }

      double minOff = 0.0;
      for (final o in rawOffsets) {
        if (o < minOff) minOff = o;
      }
      for (int i = 0; i < _cameras.length; i++) {
        if (_cameras[i].micPath != null && rawMicOffsets[i] < minOff) {
          minOff = rawMicOffsets[i];
        }
      }
      if (_masterAudioPath != null && rawMasterOffset < minOff) {
        minOff = rawMasterOffset;
      }
      final shift = minOff < 0.0 ? -minOff : 0.0;

      double totalSpan = 0.0;
      for (int i = 0; i < _cameras.length; i++) {
        _cameras[i].offsetSec = (rawOffsets[i] + shift).clamp(0.0, 99999.0);
        _cameras[i].micOffsetSec =
            (rawMicOffsets[i] + shift).clamp(0.0, 99999.0);
        final end = _cameras[i].offsetSec + _cameras[i].durationSec;
        if (end > totalSpan) totalSpan = end;
      }
      _masterAudioOffsetSec = _masterAudioPath != null
          ? (rawMasterOffset + shift).clamp(0.0, 99999.0)
          : 0.0;

      if (!mounted) return;
      setState(() {
        _totalDurationSec = totalSpan.clamp(1.0, 99999.0);
        _busyProgress = 0.36;
        _statusText =
            'Step 2/2: Building single-stream 720p Multi-Cam Grid Proxy (Zero-Lag Playback)...';
      });

      final proxyPath = await FFmpegService.buildMultiCamSyncGridProxy(
        cameraPaths: _cameras.map((c) => c.videoPath).toList(),
        cameraOffsetsSec: _cameras.map((c) => c.offsetSec).toList(),
        totalDurationSec: _totalDurationSec,
        masterAudioPath: _masterAudioPath,
        masterAudioOffsetSec: _masterAudioOffsetSec,
        cameraMicPaths: _cameras.map((c) => c.micPath).toList(),
        cameraMicOffsetsSec: _cameras.map((c) => c.micOffsetSec).toList(),
        onProgress: (pVal) {
          if (mounted) {
            setState(() {
              _busyProgress = (0.36 + pVal * 0.62).clamp(0.36, 0.98);
              _statusText =
                  'Building Lag-Free Multi-Cam Grid (${(pVal * 100).round()}%)...';
            });
          }
        },
      );

      if (!mounted) return;
      setState(() {
        _gridProxyPath = proxyPath;
        _cuts
          ..clear()
          ..add(MultiCamCutSegment(
            startSec: 0.0,
            endSec: _totalDurationSec,
            cameraIndex: 0,
            reason: 'Initial Angle',
          ));
        _liveActiveCamIdx = 0;
        _currentSec = 0.0;
        _busyProgress = 1.0;
        _statusText =
            'Multi-Cam Grid Ready! Click "2. Run AI Podcast Director" OR press Play & tap 1–${_cameras.length} live!';
      });

      await _gridPlayer.open(Media(proxyPath), play: false);
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'Multi-Cam Prep Error: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  /// Step 2 Engine: Runs the selected AI Podcast Director Mode:
  /// - 'hybrid' -> Offline Mic + Face/Mouth Motion Hybrid AI
  /// - 'audio'  -> Offline Audio Mic AutoPod AI
  /// - 'gemini' -> True Gemini Vision AI Director (watches labeled Multi-Cam frames!)
  Future<void> _runAiSpeakerAutoCut() async {
    if (_isBusy || _cameras.length < 2 || _totalDurationSec < 0.5) return;
    await _gridPlayer.pause();

    int? wideIdx;
    for (int i = 0; i < _cameras.length; i++) {
      if (_cameras[i].isWideShot) {
        wideIdx = i;
        break;
      }
    }

    if (_aiDirectorMode == 'gemini') {
      final typedKey = _geminiKeyCtrl.text.trim();
      if (typedKey.isEmpty) {
        setState(() {
          _statusText =
              'Please paste your Gemini API Key below (or switch to Offline Hybrid AI mode — 100% Free!).';
        });
        return;
      }
      AiToolsService.geminiApiKey = typedKey;
      AiToolsService.saveGeminiSettings();
    }

    setState(() {
      _isBusy = true;
      _busyProgress = 0.08;
      _statusText = _aiDirectorMode == 'gemini'
          ? 'Gemini Vision AI Director: Extracting Multi-Cam frames & watching speakers...'
          : _aiDirectorMode == 'lipsync'
              ? 'Offline Lip-Sync AI: Tracking 4 FPS face & mouth movement across ${_cameras.length} cameras...'
              : _aiDirectorMode == 'hybrid'
                  ? 'Hybrid AI Director: Analyzing Speaker Mics + Face/Mouth Motion across ${_cameras.length} cameras...'
                  : 'Audio Mic AI: Analyzing speaker loudness across ${_cameras.length} cameras...';
    });

    try {
      late List<({double startSec, double endSec, int camIndex, String reason})>
          aiCuts;

      if (_aiDirectorMode == 'gemini' && _gridProxyPath != null) {
        aiCuts = await FFmpegService.analyzeMultiCamWithGeminiVision(
          apiKey: _geminiKeyCtrl.text.trim(),
          gridProxyPath: _gridProxyPath!,
          camCount: _cameras.length,
          totalDurationSec: _totalDurationSec,
          cameraLabels: _cameras
              .map((c) =>
                  '${c.label}${c.isWideShot ? " [WIDE]" : ""} (${p.basenameWithoutExtension(c.videoPath)})')
              .toList(),
          wideCameraIndex: wideIdx,
          minHoldSec: _aiMinHoldSec,
          onProgress: (msg, pVal) {
            if (mounted) {
              setState(() {
                _statusText = msg;
                _busyProgress = pVal.clamp(0.08, 0.99);
              });
            }
          },
        );
      } else {
        aiCuts = await FFmpegService.analyzeMultiCamAiSpeakerCuts(
          cameraPaths: _cameras.map((c) => c.videoPath).toList(),
          cameraOffsetsSec: _cameras.map((c) => c.offsetSec).toList(),
          cameraMicPaths: _cameras.map((c) => c.micPath).toList(),
          cameraMicOffsetsSec: _cameras.map((c) => c.micOffsetSec).toList(),
          gridProxyPath: _gridProxyPath,
          useVisualMotion:
              _aiDirectorMode == 'hybrid' || _aiDirectorMode == 'lipsync',
          lipSyncOnly: _aiDirectorMode == 'lipsync',
          totalDurationSec: _totalDurationSec,
          minHoldSec: _aiMinHoldSec,
          sensitivity: _aiSensitivity,
          wideCameraIndex: wideIdx,
          onProgress: (pVal) {
            if (mounted) {
              setState(() => _busyProgress = pVal.clamp(0.08, 0.99));
            }
          },
        );
      }

      if (!mounted) return;
      final modeTag = _aiDirectorMode == 'gemini'
          ? 'Gemini Vision AI'
          : _aiDirectorMode == 'lipsync'
              ? 'Offline Lip-Sync AI'
              : _aiDirectorMode == 'hybrid'
                  ? 'Hybrid Mic+Face AI'
                  : 'Audio Mic AI';

      setState(() {
        _cuts
          ..clear()
          ..addAll(aiCuts.map((e) => MultiCamCutSegment(
                startSec: e.startSec,
                endSec: e.endSec,
                cameraIndex: e.camIndex.clamp(0, _cameras.length - 1),
                reason: e.reason,
              )));
        _liveActiveCamIdx = _cameraIndexAt(_currentSec);
        _busyProgress = 1.0;
        _statusText =
            '$modeTag Complete! Created ${_cuts.length} smart speaker switches — press Play to preview or click any camera to override live!';
      });
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = 'AI Director Error: $e');
      }
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  int _cameraIndexAt(double sec) {
    for (final seg in _cuts) {
      if (sec >= seg.startSec - 0.02 && sec <= seg.endSec + 0.02) {
        return seg.cameraIndex.clamp(0, math.max(0, _cameras.length - 1));
      }
    }
    return 0;
  }

  void _recordLiveCameraSwitch(int newCamIdx) {
    if (newCamIdx < 0 || newCamIdx >= _cameras.length) return;
    if (_cuts.isEmpty) {
      setState(() {
        _cuts.add(MultiCamCutSegment(
          startSec: 0.0,
          endSec: math.max(1.0, _totalDurationSec),
          cameraIndex: newCamIdx,
          reason: 'Manual Switch',
        ));
        _liveActiveCamIdx = newCamIdx;
      });
      return;
    }

    final t = _currentSec.clamp(0.0, _totalDurationSec).toDouble();
    final idx =
        _cuts.indexWhere((c) => t >= c.startSec - 0.03 && t <= c.endSec + 0.03);
    if (idx == -1) return;

    final cur = _cuts[idx];
    if (cur.cameraIndex == newCamIdx) return;

    setState(() {
      if (t - cur.startSec < 0.25) {
        cur.cameraIndex = newCamIdx;
        cur.reason = 'Manual Switch';
      } else if (cur.endSec - t < 0.25 && idx + 1 < _cuts.length) {
        _cuts[idx + 1].cameraIndex = newCamIdx;
        _cuts[idx + 1].reason = 'Manual Switch';
      } else {
        final oldEnd = cur.endSec;
        cur.endSec = t;
        _cuts.insert(
          idx + 1,
          MultiCamCutSegment(
            startSec: t,
            endSec: oldEnd,
            cameraIndex: newCamIdx,
            reason: 'Manual Live Cut',
          ),
        );
      }
      _mergeAdjacentSameCameraCuts();
      _liveActiveCamIdx = newCamIdx;
      _statusText =
          'Switched to ${_cameras[newCamIdx].label} at ${_fmtTime(t)} (${_cuts.length} total cuts)';
    });
  }

  void _mergeAdjacentSameCameraCuts() {
    for (int i = _cuts.length - 1; i > 0; i--) {
      if (_cuts[i].cameraIndex == _cuts[i - 1].cameraIndex) {
        _cuts[i - 1].endSec = _cuts[i].endSec;
        _cuts.removeAt(i);
      }
    }
  }

  void _cycleSegmentCamera(int segIdx) {
    if (segIdx < 0 || segIdx >= _cuts.length || _cameras.isEmpty) return;
    setState(() {
      _cuts[segIdx].cameraIndex =
          (_cuts[segIdx].cameraIndex + 1) % _cameras.length;
      _cuts[segIdx].reason = 'Manual Override';
      _mergeAdjacentSameCameraCuts();
      _liveActiveCamIdx = _cameraIndexAt(_currentSec);
    });
  }

  void _togglePlay() {
    if (_gridProxyPath == null) return;
    if (_isPlaying) {
      _gridPlayer.pause();
    } else {
      _gridPlayer.play();
    }
  }

  void _seekTo(double sec) {
    if (_gridProxyPath == null) return;
    final clamped =
        sec.clamp(0.0, math.max<double>(0.1, _totalDurationSec)).toDouble();
    _gridPlayer.seek(Duration(milliseconds: (clamped * 1000).round()));
    setState(() {
      _currentSec = clamped;
      _liveActiveCamIdx = _cameraIndexAt(clamped);
    });
  }

  String _fmtTime(double sec) {
    final s = sec.clamp(0.0, 359999.0).round();
    final m = s ~/ 60;
    final r = s % 60;
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }

  void _applyAndClose(String mode) {
    if (_cameras.length < 2) return;
    _gridPlayer.pause();
    final finalCuts = _cuts.isNotEmpty
        ? _cuts
        : [
            MultiCamCutSegment(
              startSec: 0.0,
              endSec: math.max(1.0, _totalDurationSec),
              cameraIndex: 0,
            ),
          ];
    Navigator.pop(
      context,
      MultiCamApplyResult(
        applyMode: mode,
        cameras: List<MultiCamCameraSource>.from(_cameras),
        cuts: finalCuts,
        masterAudioPath: _masterAudioPath,
        masterAudioOffsetSec: _masterAudioOffsetSec,
        totalDurationSec: math.max(1.0, _totalDurationSec),
        continuousAudioBed: _continuousAudioBed,
      ),
    );
  }

  Widget _buildGridQuadrantOverlay({required int camIdx}) {
    final cam = _cameras[camIdx];
    final isLive = _liveActiveCamIdx == camIdx;
    return InkWell(
      onTap: () => _recordLiveCameraSwitch(camIdx),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 110),
        decoration: BoxDecoration(
          border: Border.all(
            color: isLive ? const Color(0xFFEF4444) : Colors.white.withAlpha(28),
            width: isLive ? 3.2 : 1.0,
          ),
          color: isLive
              ? const Color(0xFFEF4444).withAlpha(16)
              : Colors.transparent,
        ),
        padding: const EdgeInsets.all(8),
        alignment: Alignment.topLeft,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: isLive
                ? const Color(0xFFEF4444)
                : Colors.black.withAlpha(185),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isLive ? Colors.white : cam.accentColor,
              width: 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLive) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                '${cam.label} [${camIdx + 1}]${cam.isWideShot ? " • WIDE" : ""}${cam.micPath != null ? " • MIC" : ""}${isLive ? "  ON AIR" : ""}',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInteractiveGridPlayer(StudioThemePalette th) {
    final isTwoCam = _cameras.length == 2;
    return AspectRatio(
      aspectRatio: 16.0 / 9.0,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: th.borderStrong),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Video(
                controller: _gridVideoCtrl,
                fit: BoxFit.contain,
                controls: (_) => const SizedBox.shrink(),
              ),
              if (isTwoCam)
                Row(
                  children: [
                    Expanded(child: _buildGridQuadrantOverlay(camIdx: 0)),
                    Expanded(child: _buildGridQuadrantOverlay(camIdx: 1)),
                  ],
                )
              else
                Column(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(child: _buildGridQuadrantOverlay(camIdx: 0)),
                          Expanded(child: _buildGridQuadrantOverlay(camIdx: 1)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: _cameras.length >= 3
                                ? _buildGridQuadrantOverlay(camIdx: 2)
                                : const SizedBox.expand(),
                          ),
                          Expanded(
                            child: _cameras.length >= 4
                                ? _buildGridQuadrantOverlay(camIdx: 3)
                                : const SizedBox.expand(),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCutTimelineBar(StudioThemePalette th) {
    final total = math.max(0.5, _totalDurationSec);
    return Container(
      height: 52,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: th.border),
      ),
      child: LayoutBuilder(
        builder: (ctx, c) {
          final w = c.maxWidth.clamp(120.0, 4000.0);
          final playheadX = ((_currentSec / total) * w).clamp(0.0, w);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => _seekTo((d.localPosition.dx / w) * total),
            onHorizontalDragUpdate: (d) =>
                _seekTo((d.localPosition.dx / w) * total),
            child: Stack(
              children: [
                for (int i = 0; i < _cuts.length; i++)
                  () {
                    final seg = _cuts[i];
                    final cam = _cameras[
                        seg.cameraIndex.clamp(0, _cameras.length - 1)];
                    final left = (seg.startSec / total) * w;
                    final segW = math.max(6.0, (seg.durationSec / total) * w);
                    return Positioned(
                      left: left,
                      top: 2,
                      bottom: 2,
                      width: segW,
                      child: Tooltip(
                        message:
                            '${cam.label} (${_fmtTime(seg.startSec)} – ${_fmtTime(seg.endSec)})'
                            '${seg.reason.isNotEmpty ? "\nAI: ${seg.reason}" : ""}'
                            '\nClick to Jump • Double-Click to Cycle Camera Angle',
                        child: GestureDetector(
                          onTap: () => _seekTo(seg.startSec + 0.05),
                          onDoubleTap: () => _cycleSegmentCamera(i),
                          child: Container(
                            margin: const EdgeInsets.only(right: 1.5),
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: cam.accentColor.withAlpha(85),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: cam.accentColor),
                            ),
                            child: segW >= 34
                                ? Text(
                                    cam.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.clip,
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    );
                  }(),
                Positioned(
                  left: (playheadX - 1.0).clamp(0.0, w - 2.0),
                  top: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      width: 2.2,
                      color: const Color(0xFFEF4444),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _aiModePill({
    required String modeId,
    required String label,
    required String tooltip,
    required Color color,
  }) {
    final selected = _aiDirectorMode == modeId;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            onTap: _isBusy
                ? null
                : () => setState(() => _aiDirectorMode = modeId),
            borderRadius: BorderRadius.circular(5),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4.5, horizontal: 3),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? color.withAlpha(55) : Colors.black26,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: selected ? color : Colors.white24,
                  width: selected ? 1.3 : 0.8,
                ),
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: selected ? Colors.white : Colors.white60,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final hasGrid = _gridProxyPath != null && File(_gridProxyPath!).existsSync();

    return Dialog(
      backgroundColor: th.bgPanel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: th.borderStrong, width: 1.2),
      ),
      child: SizedBox(
        width: 1020,
        height: 700,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // HEADER
            Container(
              padding: const EdgeInsets.fromLTRB(16, 11, 12, 11),
              decoration: BoxDecoration(
                color: th.bgHeader,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(14)),
                border: Border(bottom: BorderSide(color: th.border)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [th.accent, th.accentAlt],
                      ),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: const Icon(Icons.grid_view_rounded,
                        size: 16, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Multi-Cam AI Podcast Studio (2–4 Cameras • Hybrid & Gemini Vision AI)',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.bold,
                            color: th.textPrimary,
                          ),
                        ),
                        Text(
                          'Zero-Lag 720p Grid Proxy • Per-Camera Speaker Mics • Offline Face+Mic Hybrid AI • Gemini Vision Director • Full-Res Export',
                          style: TextStyle(fontSize: 10.8, color: th.textMuted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close Multi-Cam Studio',
                    onPressed: _isBusy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded, size: 19),
                  ),
                ],
              ),
            ),

            // MAIN WORKSPACE: LEFT CAMERAS + AI DIRECTOR | RIGHT LIVE MONITOR
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // LEFT COLUMN
                    SizedBox(
                      width: 345,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Text(
                                'Camera Angles (${_cameras.length}/4)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: th.textPrimary,
                                ),
                              ),
                              const Spacer(),
                              if (widget.availableProjectVideos.isNotEmpty &&
                                  _cameras.length < 4)
                                TextButton(
                                  onPressed: _isBusy
                                      ? null
                                      : () => _loadPathsAsCameras(
                                          widget.availableProjectVideos),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 2),
                                    minimumSize: Size.zero,
                                  ),
                                  child: const Text('From Bin',
                                      style: TextStyle(fontSize: 11)),
                                ),
                              const SizedBox(width: 4),
                              ElevatedButton.icon(
                                onPressed: (_isBusy || _cameras.length >= 4)
                                    ? null
                                    : _pickCameraVideos,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: th.accent,
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                ),
                                icon: const Icon(Icons.add_rounded, size: 14),
                                label: const Text('Add Cam',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: th.bgInput,
                                borderRadius: BorderRadius.circular(9),
                                border: Border.all(color: th.border),
                              ),
                              child: _cameras.isEmpty
                                  ? Center(
                                      child: Text(
                                        'Click "+ Add Cam" to import\n2, 3, or 4 camera angle videos\n(You can link a separate Mic to each camera!)',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: th.textMuted,
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      itemCount: _cameras.length,
                                      separatorBuilder: (_, __) =>
                                          const SizedBox(height: 6),
                                      itemBuilder: (_, i) {
                                        final cam = _cameras[i];
                                        final hasMic = cam.micPath != null &&
                                            cam.micPath!.isNotEmpty;
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: th.bgSurface,
                                            borderRadius:
                                                BorderRadius.circular(7),
                                            border: Border.all(
                                              color: cam.accentColor
                                                  .withAlpha(140),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Row(
                                                children: [
                                                  Container(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                        horizontal: 6,
                                                        vertical: 2.5),
                                                    decoration: BoxDecoration(
                                                      color: cam.accentColor
                                                          .withAlpha(36),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              5),
                                                    ),
                                                    child: Text(
                                                      cam.label,
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                        color: cam.accentColor,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          p.basename(
                                                              cam.videoPath),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: Colors.white,
                                                          ),
                                                        ),
                                                        Text(
                                                          '${_fmtTime(cam.durationSec)} • Sync +${cam.offsetSec.toStringAsFixed(2)}s',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 9.5,
                                                            fontFamily:
                                                                'Consolas',
                                                            color:
                                                                Colors.white54,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  Tooltip(
                                                    message: hasMic
                                                        ? 'Linked Speaker Mic: ${p.basename(cam.micPath!)}\nClick to change'
                                                        : 'Link dedicated Speaker Mic Audio (XLR / Lapel) for ${cam.label}',
                                                    child: InkWell(
                                                      onTap: _isBusy
                                                          ? null
                                                          : () =>
                                                              _pickCameraMic(i),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 5,
                                                                vertical: 2.5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: hasMic
                                                              ? const Color(
                                                                      0xFF22C55E)
                                                                  .withAlpha(42)
                                                              : Colors.white
                                                                  .withAlpha(10),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                          border: Border.all(
                                                            color: hasMic
                                                                ? const Color(
                                                                    0xFF4ADE80)
                                                                : Colors
                                                                    .white24,
                                                          ),
                                                        ),
                                                        child: Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            Icon(
                                                              Icons.mic_rounded,
                                                              size: 10.5,
                                                              color: hasMic
                                                                  ? const Color(
                                                                      0xFF4ADE80)
                                                                  : Colors
                                                                      .white60,
                                                            ),
                                                            const SizedBox(
                                                                width: 2),
                                                            Text(
                                                              hasMic
                                                                  ? 'Mic'
                                                                  : '+Mic',
                                                              style: TextStyle(
                                                                fontSize: 9,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .bold,
                                                                color: hasMic
                                                                    ? const Color(
                                                                        0xFF86EFAC)
                                                                    : Colors
                                                                        .white60,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Tooltip(
                                                    message:
                                                        'Mark as Wide / Group Shot (AI cuts here when 2+ speakers talk/laugh)',
                                                    child: InkWell(
                                                      onTap: _isBusy
                                                          ? null
                                                          : () => setState(() {
                                                                final next = !cam
                                                                    .isWideShot;
                                                                for (final c
                                                                    in _cameras) {
                                                                  c.isWideShot =
                                                                      false;
                                                                }
                                                                cam.isWideShot =
                                                                    next;
                                                              }),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              4),
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 5,
                                                                vertical: 2.5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: cam.isWideShot
                                                              ? const Color(
                                                                      0xFFFACC15)
                                                                  .withAlpha(45)
                                                              : Colors.white
                                                                  .withAlpha(10),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(4),
                                                          border: Border.all(
                                                            color: cam
                                                                    .isWideShot
                                                                ? const Color(
                                                                    0xFFFACC15)
                                                                : Colors
                                                                    .white24,
                                                          ),
                                                        ),
                                                        child: Text(
                                                          'Wide',
                                                          style: TextStyle(
                                                            fontSize: 9,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: cam
                                                                    .isWideShot
                                                                ? const Color(
                                                                    0xFFFACC15)
                                                                : Colors
                                                                    .white54,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  InkWell(
                                                    onTap: _isBusy
                                                        ? null
                                                        : () => setState(() {
                                                              _cameras
                                                                  .removeAt(i);
                                                              for (int k = 0;
                                                                  k <
                                                                      _cameras
                                                                          .length;
                                                                  k++) {
                                                                _cameras[k]
                                                                        .label =
                                                                    'CAM ${k + 1}';
                                                              }
                                                              _gridProxyPath =
                                                                  null;
                                                              _cuts.clear();
                                                            }),
                                                    child: const Icon(
                                                        Icons.close_rounded,
                                                        size: 14.5,
                                                        color: Colors.white54),
                                                  ),
                                                ],
                                              ),
                                              if (hasMic)
                                                Padding(
                                                  padding:
                                                      const EdgeInsets.only(
                                                          top: 4),
                                                  child: Row(
                                                    children: [
                                                      const Icon(
                                                          Icons
                                                              .subdirectory_arrow_right_rounded,
                                                          size: 12,
                                                          color: Color(
                                                              0xFF4ADE80)),
                                                      const SizedBox(width: 4),
                                                      Expanded(
                                                        child: Text(
                                                          'Speaker Mic: ${p.basename(cam.micPath!)} (+${cam.micOffsetSec.toStringAsFixed(2)}s)',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 9.5,
                                                            color: Color(
                                                                0xFF86EFAC),
                                                          ),
                                                        ),
                                                      ),
                                                      InkWell(
                                                        onTap: _isBusy
                                                            ? null
                                                            : () => setState(() {
                                                                  cam.micPath =
                                                                      null;
                                                                  _gridProxyPath =
                                                                      null;
                                                                }),
                                                        child: const Icon(
                                                            Icons.close_rounded,
                                                            size: 12,
                                                            color:
                                                                Colors.white54),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                            ),
                          ),
                          const SizedBox(height: 7),

                          // Master Podcast Audio Picker (Optional)
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _isBusy ? null : _pickMasterAudio,
                                  icon: const Icon(Icons.graphic_eq_rounded,
                                      size: 14, color: Color(0xFF4ADE80)),
                                  label: Text(
                                    _masterAudioPath == null
                                        ? 'Master Audio Mix (Optional)'
                                        : 'Master: ${p.basename(_masterAudioPath!)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10.8),
                                  ),
                                ),
                              ),
                              if (_masterAudioPath != null) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: 'Clear Master Audio',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: _isBusy
                                      ? null
                                      : () => setState(
                                          () => _masterAudioPath = null),
                                  icon: const Icon(Icons.close_rounded,
                                      size: 15),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 5),
                          StudioCompactToggle(
                            label: 'Auto-Sync Waveforms (Cameras + Mics)',
                            value: _autoWaveformSync,
                            activeColor: th.accent,
                            enabled: !_isBusy,
                            boxed: true,
                            onChanged: (v) =>
                                setState(() => _autoWaveformSync = v),
                          ),
                          const SizedBox(height: 6),
                          ElevatedButton.icon(
                            onPressed: (_isBusy || _cameras.length < 2)
                                ? null
                                : _syncAndBuildGrid,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: th.accent,
                              foregroundColor: Colors.black,
                              padding: const EdgeInsets.symmetric(vertical: 9),
                            ),
                            icon: const Icon(Icons.sync_rounded, size: 15.5),
                            label: Text(
                              hasGrid
                                  ? 'Re-Sync & Rebuild Grid'
                                  : '1. Sync & Build Lag-Free Grid',
                              style: const TextStyle(
                                  fontSize: 11.8, fontWeight: FontWeight.bold),
                            ),
                          ),
                          const SizedBox(height: 8),

                          // AI PODCAST DIRECTOR CARD (3 MODES: HYBRID + MIC + GEMINI VISION!)
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: const Color(0xFFA855F7).withAlpha(22),
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(
                                color: const Color(0xFFA855F7).withAlpha(115),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.auto_awesome_rounded,
                                        size: 14, color: Color(0xFFD8B4FE)),
                                    const SizedBox(width: 6),
                                    const Expanded(
                                      child: Text(
                                        'AI Podcast Director',
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFFE9D5FF),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      'Hold ${_aiMinHoldSec.toStringAsFixed(1)}s',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontFamily: 'Consolas',
                                        color: Color(0xFFD8B4FE),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    _aiModePill(
                                      modeId: 'hybrid',
                                      label: 'Hybrid AI',
                                      tooltip:
                                          '100% Offline: Combines Speaker Mics + Visual Face/Mouth Motion (Works even with 1 shared room mic!)',
                                      color: const Color(0xFF06B6D4),
                                    ),
                                    _aiModePill(
                                      modeId: 'lipsync',
                                      label: 'Lip-Sync',
                                      tooltip:
                                          '100% Offline Face/Mouth Movement AI (Best when all cameras share 1 mic or have NO audio!)',
                                      color: const Color(0xFFEC4899),
                                    ),
                                    _aiModePill(
                                      modeId: 'audio',
                                      label: 'Mic Only',
                                      tooltip:
                                          '100% Offline AutoPod Style: Fastest when every speaker has their own Mic track',
                                      color: const Color(0xFF22C55E),
                                    ),
                                    _aiModePill(
                                      modeId: 'gemini',
                                      label: 'Gemini AI',
                                      tooltip:
                                          'True Multimodal Vision AI: Gemini literally watches your Multi-Cam frames & directs pro podcast cuts!',
                                      color: const Color(0xFFA855F7),
                                    ),
                                  ],
                                ),
                                if (_aiDirectorMode == 'gemini') ...[
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    height: 30,
                                    child: TextField(
                                      controller: _geminiKeyCtrl,
                                      obscureText: true,
                                      style: const TextStyle(
                                          fontSize: 11, color: Colors.white),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        filled: true,
                                        fillColor: th.bgInput,
                                        hintText:
                                            'Paste Gemini API Key (saved automatically)',
                                        hintStyle: const TextStyle(
                                            fontSize: 10.5,
                                            color: Colors.white38),
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 6),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          borderSide: BorderSide(
                                              color: th.borderStrong),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                                SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2.3,
                                    thumbShape: const RoundSliderThumbShape(
                                        enabledThumbRadius: 4.5),
                                  ),
                                  child: Slider(
                                    value: _aiMinHoldSec,
                                    min: 1.2,
                                    max: 6.0,
                                    divisions: 16,
                                    activeColor: const Color(0xFFA855F7),
                                    onChanged: _isBusy
                                        ? null
                                        : (v) =>
                                            setState(() => _aiMinHoldSec = v),
                                  ),
                                ),
                                ElevatedButton.icon(
                                  onPressed: (_isBusy || !hasGrid)
                                      ? null
                                      : _runAiSpeakerAutoCut,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _aiDirectorMode == 'gemini'
                                        ? const Color(0xFFA855F7)
                                        : _aiDirectorMode == 'lipsync'
                                            ? const Color(0xFFDB2777)
                                            : _aiDirectorMode == 'hybrid'
                                                ? const Color(0xFF0891B2)
                                                : const Color(0xFF16A34A),
                                    foregroundColor: Colors.white,
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                  ),
                                  icon: Icon(
                                    _aiDirectorMode == 'gemini'
                                        ? Icons.auto_awesome_rounded
                                        : _aiDirectorMode == 'hybrid'
                                            ? Icons.face_retouching_natural_rounded
                                            : Icons.graphic_eq_rounded,
                                    size: 15,
                                  ),
                                  label: Text(
                                    _aiDirectorMode == 'gemini'
                                        ? '2. Direct Cuts with Gemini Vision AI'
                                        : _aiDirectorMode == 'lipsync'
                                            ? '2. Auto-Cut (Offline Lip-Sync AI)'
                                            : _aiDirectorMode == 'hybrid'
                                                ? '2. Auto-Cut (Mic + Face Motion AI)'
                                                : '2. Auto-Cut (Audio Mic AI)',
                                    style: const TextStyle(
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(width: 14),

                    // RIGHT COLUMN: LAG-FREE MULTI-CAM MONITOR + LIVE CUT TRACK
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Center(
                              child: hasGrid
                                  ? _buildInteractiveGridPlayer(th)
                                  : Container(
                                      decoration: BoxDecoration(
                                        color: th.bgInput,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: th.border),
                                      ),
                                      alignment: Alignment.center,
                                      padding: const EdgeInsets.all(24),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.videocam_rounded,
                                              size: 38, color: th.accentSoft),
                                          const SizedBox(height: 10),
                                          Text(
                                            'Zero-Lag Multi-Cam AI Monitor',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                              color: th.textPrimary,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            '• Step 1: Add 2–4 Cameras (+ optional Speaker Mics per camera) & click Sync & Build Grid\n'
                                            '• Step 2: Run Hybrid AI (Offline Mic+Face Motion) OR Gemini Vision AI Director\n'
                                            '• Override anytime live while playing: click any camera tile or press keys [1] [2] [3] [4]\n'
                                            '• Step 3: Apply to Timeline — uses your ORIGINAL full-res 1080p/4K files!',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: th.textMuted,
                                              height: 1.55,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 8),

                          // TRANSPORT + LIVE ANGLE SWITCH BUTTONS
                          Row(
                            children: [
                              IconButton(
                                tooltip: 'Play / Pause (Space)',
                                onPressed: (!hasGrid || _isBusy)
                                    ? null
                                    : _togglePlay,
                                icon: Icon(
                                  _isPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_filled_rounded,
                                  size: 28,
                                  color: th.accent,
                                ),
                              ),
                              Text(
                                '${_fmtTime(_currentSec)} / ${_fmtTime(_totalDurationSec)}',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontFamily: 'Consolas',
                                  color: Colors.white70,
                                ),
                              ),
                              const SizedBox(width: 10),
                              const Text(
                                'Live Switch:',
                                style: TextStyle(
                                    fontSize: 11, color: Colors.white54),
                              ),
                              const SizedBox(width: 6),
                              for (int i = 0; i < _cameras.length; i++)
                                Padding(
                                  padding: const EdgeInsets.only(right: 5),
                                  child: InkWell(
                                    onTap: (!hasGrid || _isBusy)
                                        ? null
                                        : () => _recordLiveCameraSwitch(i),
                                    borderRadius: BorderRadius.circular(5),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: _liveActiveCamIdx == i
                                            ? _cameras[i].accentColor
                                            : _cameras[i]
                                                .accentColor
                                                .withAlpha(28),
                                        borderRadius: BorderRadius.circular(5),
                                        border: Border.all(
                                            color: _cameras[i].accentColor),
                                      ),
                                      child: Text(
                                        '${i + 1}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: _liveActiveCamIdx == i
                                              ? Colors.black
                                              : Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              const Spacer(),
                              if (_cuts.isNotEmpty)
                                Text(
                                  '${_cuts.length} cut(s)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'Consolas',
                                    color: Color(0xFF67E8F9),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          _buildCutTimelineBar(th),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // PROGRESS BAR
            if (_isBusy)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 4,
                    value: _busyProgress > 0 ? _busyProgress : null,
                    backgroundColor: th.bgSurface,
                    color: th.accent,
                  ),
                ),
              ),

            // FOOTER ACTIONS
            Container(
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
              decoration: BoxDecoration(
                color: th.bgHeader,
                borderRadius:
                    const BorderRadius.vertical(bottom: Radius.circular(14)),
                border: Border(top: BorderSide(color: th.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _statusText,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.2, color: th.textMuted),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Tooltip(
                    message:
                        'Place uncut synced Master Audio or Linked Speaker Mics on A2+ & mute V1 cut audio (Zero clicks!)',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: _continuousAudioBed,
                          activeColor: th.accent,
                          onChanged: _isBusy
                              ? null
                              : (v) => setState(
                                  () => _continuousAudioBed = v ?? true),
                        ),
                        const Text(
                          'Smooth Audio Bed',
                          style: TextStyle(fontSize: 11, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: (_isBusy || _cameras.length < 2)
                        ? null
                        : () => _applyAndClose('stacked_layers'),
                    icon: const Icon(Icons.layers_rounded, size: 14),
                    label: const Text('Apply Stacked (V1–V4)',
                        style: TextStyle(fontSize: 11.5)),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: (_isBusy || !hasGrid)
                        ? null
                        : () => _applyAndClose('v1_cuts'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: th.accent,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 9),
                    ),
                    icon: const Icon(Icons.check_circle_rounded, size: 15),
                    label: Text(
                      '3. Apply Auto-Cut to Timeline (${_cuts.length})',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
