import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/offline_ai_service.dart';
import 'color_picker_dialog.dart';

/// Compact, On-Demand 100% Offline Open-Source AI Studio Card for the AI Tools Tab:
/// - Text-Based Video Editing (Descript Style + Auto Filler/Retake Detector)
/// - Local AI Podcast Brain (Auto YouTube Chapters + Viral Shorts/Reels Finder)
/// - Neural Audio & Video Separation (Remove Music / Remove Vocals via UVR MDX-Net ONNX + Remove Audio Only + Remove Video Only)
/// - Auto Beat Markers on Every Beat + Auto-Cut Video on Beat Markers + Beat-Sync Clips/Photos + Face-Track Reframe 2.0
/// - Offline Real-ESRGAN Vulkan GPU Video Upscaler (2x / 4x)
/// - Built-in On-Demand Model Manager (keeps installer lightweight!)
class OfflineAiStudioCard extends StatefulWidget {
  final bool isProcessing;
  final String? activeVideoPath;
  final String? activeAudioPath;
  final double totalDurationSec;
  final List<CaptionItem> captions;
  final List<TimelineMarker> markers;
  final Future<List<CaptionItem>> Function() onEnsureTranscript;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final void Function(List<({double start, double end})> cutRanges)
      onApplyTextCuts;
  final void Function(
    List<TimelineMarker> markers, {
    String statusPrefix,
    bool replaceExistingBeatMarkers,
  }) onAddTimelineMarkers;
  final Future<void> Function({
    required String title,
    required double startSec,
    required double endSec,
  }) onCreateViralShortSequence;
  final void Function(List<double> beatsSec, int beatsPerCut)
      onAutoBeatSyncV1Clips;
  final void Function(List<double> beatsSec, {bool addBeatFlash})
      onAutoCutVideoOnBeats;
  final Future<void> Function(String videoPath, {bool replaceInPlace})
      onVideoReady;
  final Future<void> Function(String audioPath, {bool removeActiveVideoClip})
      onAudioReady;
  final void Function(String outputPath) onOutputReady;
  final void Function(double sec) onSeekTo;

  const OfflineAiStudioCard({
    super.key,
    required this.isProcessing,
    required this.activeVideoPath,
    this.activeAudioPath,
    required this.totalDurationSec,
    required this.captions,
    this.markers = const [],
    required this.onEnsureTranscript,
    required this.onStatusUpdate,
    required this.onApplyTextCuts,
    required this.onAddTimelineMarkers,
    required this.onCreateViralShortSequence,
    required this.onAutoBeatSyncV1Clips,
    required this.onAutoCutVideoOnBeats,
    required this.onVideoReady,
    required this.onAudioReady,
    required this.onOutputReady,
    required this.onSeekTo,
  });

  @override
  State<OfflineAiStudioCard> createState() => _OfflineAiStudioCardState();
}

class _OfflineAiStudioCardState extends State<OfflineAiStudioCard> {
  bool _expanded = true;
  int _subTab = 0; // 0: Text Cut, 1: Brain, 2: Stems, 3: Beat/Trk, 4: Upscale

  // Text-Based Editing State
  final Set<String> _cutCaptionIds = {};
  final Map<String, String> _fillerReasons = {};

  // Offline Podcast Brain State
  List<OfflineViralClip> _viralClips = const [];

  // Neural Stems & Track Removal State
  bool _applyStemDirectlyToVideo = true;
  bool _removeVideoClipOnAudioOnly = false;

  // Beat Markers + Auto-Edit + Face-Track Reframe State
  String _reframeRatio = '9:16';
  bool _reframeReplaceInPlace = true;
  double _detectedBpm = 0.0;
  List<double> _detectedBeats = const [];
  int _beatsPerCut = 1; // Default 1 = mark EVERY beat!
  double _beatSensitivity = 0.58;
  bool _addBeatFlashTransition = false;

  // Upscaler State
  int _upscaleFactor = 2;
  String _upscaleEngineMode = 'neural'; // 'neural' (Real-ESRGAN Vulkan) or 'fast_cpu' (Intel/Any CPU)
  bool _upscaleAutoCpuFallback = true;
  bool _upscaleReplaceInPlace = false;

  String _fmtSec(double s) {
    final total = s.clamp(0.0, 359999.0).round();
    final m = total ~/ 60;
    final r = total % 60;
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }

  /// Collects existing Beat Markers from Timeline ruler (so user edits to Beat Markers are respected!)
  List<double> get _timelineBeatMarkerTimes {
    final list = widget.markers
        .where((m) =>
            m.id.startsWith('beat_') ||
            m.label.toLowerCase().startsWith('beat'))
        .map((m) => m.timeSec)
        .toList()
      ..sort();
    return list;
  }

  /// Opens On-Demand Offline AI Model Manager Dialog (Download / Cancel / Delete)
  Future<void> _showModelManagerDialog() async {
    final th = StudioTheme.current;
    String? downloadingId;
    double dlProg = 0.0;
    String dlStatus =
        'Download only the open-source models you need. Models stay 100% offline forever!';

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          backgroundColor: th.bgPanel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: th.borderStrong),
          ),
          title: Row(
            children: [
              const Icon(Icons.download_for_offline_rounded,
                  size: 19, color: Color(0xFF22D3EE)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'On-Demand Offline AI Models Manager',
                  style: TextStyle(fontSize: 13.5),
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: downloadingId != null
                    ? null
                    : () => Navigator.pop(ctx),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
            ],
          ),
          content: SizedBox(
            width: 530,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    dlStatus,
                    style: TextStyle(fontSize: 11, color: th.textMuted),
                  ),
                  if (downloadingId != null) ...[
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        minHeight: 5,
                        value: dlProg > 0 ? dlProg : null,
                        backgroundColor: th.bgSurface,
                        color: const Color(0xFF22D3EE),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  for (final spec in OfflineAiService.allModels)
                    () {
                      final installed =
                          OfflineAiService.isModelInstalled(spec.id);
                      final isThisDl = downloadingId == spec.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 7),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: th.bgInput,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: installed
                                ? const Color(0xFF22C55E).withAlpha(125)
                                : th.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              installed
                                  ? Icons.check_circle_rounded
                                  : Icons.cloud_download_outlined,
                              size: 18,
                              color: installed
                                  ? const Color(0xFF4ADE80)
                                  : const Color(0xFF22D3EE),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          spec.name,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1.5),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withAlpha(14),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          spec.sizeLabel,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            fontFamily: 'Consolas',
                                            color: Colors.white70,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    spec.subtitle,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: Colors.white54,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (isThisDl)
                              OutlinedButton(
                                onPressed: () {
                                  OfflineAiService.cancelActiveTask();
                                },
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.redAccent,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Cancel',
                                    style: TextStyle(fontSize: 10.5)),
                              )
                            else if (installed)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'Ready',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF4ADE80),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  IconButton(
                                    tooltip: 'Delete model to free disk space',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: downloadingId != null
                                        ? null
                                        : () {
                                            OfflineAiService.deleteModel(
                                                spec.id);
                                            setDlg(() {
                                              dlStatus =
                                                  'Removed ${spec.name} from disk.';
                                            });
                                            if (mounted) setState(() {});
                                          },
                                    icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 16,
                                        color: Colors.redAccent),
                                  ),
                                ],
                              )
                            else
                              ElevatedButton(
                                onPressed: downloadingId != null
                                    ? null
                                    : () async {
                                        setDlg(() {
                                          downloadingId = spec.id;
                                          dlProg = 0.03;
                                          dlStatus =
                                              'Starting download: ${spec.name}...';
                                        });
                                        try {
                                          await OfflineAiService.downloadModel(
                                            spec.id,
                                            onProgress: (msg, prog) {
                                              setDlg(() {
                                                dlStatus = msg;
                                                dlProg = prog;
                                              });
                                            },
                                          );
                                          setDlg(() {
                                            downloadingId = null;
                                            dlProg = 1.0;
                                            dlStatus =
                                                '${spec.name} installed & ready 100% offline!';
                                          });
                                          if (mounted) setState(() {});
                                        } catch (e) {
                                          setDlg(() {
                                            downloadingId = null;
                                            dlProg = 0.0;
                                            dlStatus = OfflineAiService
                                                    .isCancelRequested
                                                ? 'Download cancelled.'
                                                : 'Download error: $e';
                                          });
                                        }
                                      },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF06B6D4),
                                  foregroundColor: Colors.black,
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 6),
                                  minimumSize: Size.zero,
                                ),
                                child: const Text('Download',
                                    style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold)),
                              ),
                          ],
                        ),
                      );
                    }(),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: downloadingId != null ? null : () => Navigator.pop(ctx),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _ensureCaptionsAndScanFillers() async {
    if (widget.isProcessing) return;
    List<CaptionItem> caps = widget.captions;
    if (caps.isEmpty) {
      if (widget.activeVideoPath == null) {
        widget.onStatusUpdate(false, 'Add a video to Timeline first.', 0.0);
        return;
      }
      widget.onStatusUpdate(
          true, 'Offline Whisper: Transcribing for Text-Based Editing...', 0.12);
      try {
        caps = await widget.onEnsureTranscript();
      } catch (e) {
        widget.onStatusUpdate(false, 'Transcription error: $e', 0.0);
        return;
      } finally {
        widget.onStatusUpdate(false, 'Transcript ready!', 1.0);
      }
    }
    final hits = OfflineAiService.detectFillersAndRetakes(caps);
    if (!mounted) return;
    setState(() {
      _fillerReasons.clear();
      for (final h in hits) {
        _fillerReasons[h.captionId] = h.reason;
        _cutCaptionIds.add(h.captionId);
      }
    });
    widget.onStatusUpdate(
      false,
      hits.isEmpty
          ? 'No filler words/retakes auto-detected — click any sentence below to strike & cut it!'
          : 'Auto-marked ${hits.length} filler/retake block(s) — click "Cut Selected from Video"!',
      1.0,
    );
  }

  void _applySelectedTextCuts() {
    if (widget.isProcessing || _cutCaptionIds.isEmpty) return;
    final ranges = <({double start, double end})>[];
    for (final cap in widget.captions) {
      if (_cutCaptionIds.contains(cap.id)) {
        ranges.add((start: cap.startSec, end: cap.endSec));
      }
    }
    if (ranges.isEmpty) return;
    setState(() {
      _cutCaptionIds.clear();
      _fillerReasons.clear();
    });
    widget.onApplyTextCuts(ranges);
  }

  Future<void> _runAutoChapters() async {
    if (widget.isProcessing) return;
    List<CaptionItem> caps = widget.captions;
    if (caps.isEmpty) {
      if (widget.activeVideoPath == null) {
        widget.onStatusUpdate(false, 'Add a video to Timeline first.', 0.0);
        return;
      }
      widget.onStatusUpdate(true, 'Transcribing video for Offline Chapters...', 0.10);
      try {
        caps = await widget.onEnsureTranscript();
      } catch (e) {
        widget.onStatusUpdate(false, 'Transcription failed: $e', 0.0);
        return;
      }
    }
    if (caps.isEmpty) {
      widget.onStatusUpdate(false, 'No transcript available for Chapters.', 0.0);
      return;
    }

    widget.onStatusUpdate(true, 'Offline AI Brain: Generating Chapters...', 0.25);
    try {
      final res = await OfflineAiService.generateOfflineChapters(
        caps,
        widget.totalDurationSec,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      final stamp = DateTime.now().microsecondsSinceEpoch;
      const palette = ['#22C55E', '#06B6D4', '#A855F7', '#FACC15', '#F97316', '#EC4899'];
      final markers = <TimelineMarker>[
        for (int i = 0; i < res.chapters.length; i++)
          TimelineMarker(
            id: 'ai_ch_${stamp}_$i',
            timeSec: res.chapters[i].timeSec,
            label: res.chapters[i].title,
            note: res.chapters[i].note,
            colorHex: palette[i % palette.length],
          ),
      ];
      widget.onStatusUpdate(false, 'Added ${markers.length} AI Chapters!', 1.0);
      widget.onAddTimelineMarkers(
        markers,
        statusPrefix: res.usedLocalLlm ? 'Local Qwen AI Chapters' : 'Offline Auto Chapters',
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Auto Chapters error: $e', 0.0);
    }
  }

  Future<void> _runFindViralClips() async {
    if (widget.isProcessing) return;
    List<CaptionItem> caps = widget.captions;
    if (caps.isEmpty) {
      if (widget.activeVideoPath == null) {
        widget.onStatusUpdate(false, 'Add a video to Timeline first.', 0.0);
        return;
      }
      widget.onStatusUpdate(true, 'Transcribing video to find Viral Shorts...', 0.10);
      try {
        caps = await widget.onEnsureTranscript();
      } catch (e) {
        widget.onStatusUpdate(false, 'Transcription failed: $e', 0.0);
        return;
      }
    }
    if (caps.isEmpty) {
      widget.onStatusUpdate(false, 'No transcript available.', 0.0);
      return;
    }

    widget.onStatusUpdate(true, 'Offline AI Brain: Scanning for Viral Shorts...', 0.25);
    try {
      final clips = await OfflineAiService.findOfflineViralClips(
        caps,
        widget.totalDurationSec,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      if (mounted) setState(() => _viralClips = clips);
      widget.onStatusUpdate(
        false,
        'Found ${clips.length} Viral Shorts! Click "9:16 Tab" on any clip below.',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Viral Clip Finder error: $e', 0.0);
    }
  }

  /// Neural Stem Separation: Remove Music (Vocals Only) OR Remove Vocals (Music Only)
  Future<void> _runStemSplit(String stemMode) async {
    final activeVid = widget.activeVideoPath;
    final target = (_applyStemDirectlyToVideo &&
            activeVid != null &&
            File(activeVid).existsSync())
        ? activeVid
        : (widget.activeAudioPath ?? activeVid);

    if (widget.isProcessing || target == null || !File(target).existsSync()) {
      widget.onStatusUpdate(false, 'Add a Video or Audio clip to Timeline first.', 0.0);
      return;
    }

    final isVocals = stemMode == 'vocals';
    widget.onStatusUpdate(
      true,
      isVocals
          ? 'Removing Music (Extracting Vocals Only)...'
          : 'Removing Vocals (Extracting Music Only)...',
      0.10,
    );
    try {
      final res = await OfflineAiService.separateMusicStem(
        target,
        stemMode: stemMode,
        onProgress: (msg, pVal) => widget.onStatusUpdate(
          true,
          msg,
          _applyStemDirectlyToVideo && activeVid != null ? pVal * 0.88 : pVal,
        ),
      );

      if (_applyStemDirectlyToVideo &&
          activeVid != null &&
          File(activeVid).existsSync() &&
          target == activeVid) {
        final muxedVideo = await OfflineAiService.muxStemIntoVideo(
          activeVid,
          res.outputPath,
          suffixTag: isVocals ? 'no_music' : 'no_vocals',
          onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
        );
        widget.onOutputReady(muxedVideo);
        await widget.onVideoReady(muxedVideo, replaceInPlace: true);
        widget.onStatusUpdate(
          false,
          '${isVocals ? "Music Removed" : "Vocals Removed"} (${res.engineUsed}): ${p.basename(muxedVideo)}',
          1.0,
        );
      } else {
        widget.onOutputReady(res.outputPath);
        await widget.onAudioReady(res.outputPath);
        widget.onStatusUpdate(
          false,
          '${isVocals ? "Vocals Only" : "Music Only"} stem ready (${res.engineUsed}): ${p.basename(res.outputPath)}',
          1.0,
        );
      }
    } catch (e) {
      widget.onStatusUpdate(false, 'Stem Separation error: $e', 0.0);
    }
  }

  /// 1-Click Remove Audio Only (Creates Silent Video Losslessly)
  Future<void> _runRemoveAudioOnly() async {
    final vid = widget.activeVideoPath;
    if (widget.isProcessing || vid == null || !File(vid).existsSync()) {
      widget.onStatusUpdate(false, 'Select a V1 video clip first.', 0.0);
      return;
    }
    widget.onStatusUpdate(true, 'Removing Audio Only (Silent Video)...', 0.15);
    try {
      final silentPath = await OfflineAiService.stripAudioFromVideo(
        vid,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      widget.onOutputReady(silentPath);
      await widget.onVideoReady(silentPath, replaceInPlace: true);
      widget.onStatusUpdate(
        false,
        'Audio Removed! Silent video ready: ${p.basename(silentPath)}',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Remove Audio error: $e', 0.0);
    }
  }

  /// 1-Click Remove Video Only (Extracts Audio Track Only!)
  Future<void> _runRemoveVideoOnly() async {
    final vid = widget.activeVideoPath;
    if (widget.isProcessing || vid == null || !File(vid).existsSync()) {
      widget.onStatusUpdate(false, 'Select a V1 video clip first.', 0.0);
      return;
    }
    widget.onStatusUpdate(true, 'Removing Video & Extracting Audio Only...', 0.15);
    try {
      final audioPath = await OfflineAiService.stripVideoKeepAudio(
        vid,
        format: 'wav',
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      widget.onOutputReady(audioPath);
      await widget.onAudioReady(
        audioPath,
        removeActiveVideoClip: _removeVideoClipOnAudioOnly,
      );
      widget.onStatusUpdate(
        false,
        _removeVideoClipOnAudioOnly
            ? 'Video Removed — Audio Only on Timeline: ${p.basename(audioPath)}'
            : 'Extracted Audio Track: ${p.basename(audioPath)}',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Remove Video error: $e', 0.0);
    }
  }

  Future<void> _runFaceTrackReframe() async {
    final vid = widget.activeVideoPath;
    if (widget.isProcessing || vid == null || !File(vid).existsSync()) {
      widget.onStatusUpdate(false, 'Select a V1 video clip first.', 0.0);
      return;
    }
    widget.onStatusUpdate(
      true,
      'Face-Tracking AI: Scanning moving speaker for $_reframeRatio...',
      0.06,
    );
    try {
      final res = await OfflineAiService.faceTrackAutoReframe(
        vid,
        targetRatio: _reframeRatio,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      widget.onOutputReady(res.outputPath);
      await widget.onVideoReady(
        res.outputPath,
        replaceInPlace: _reframeReplaceInPlace,
      );
      widget.onStatusUpdate(
        false,
        'Face-Tracked $_reframeRatio Ready (${res.trackedKeyframes} smooth keyframes)!',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Face-Track error: $e', 0.0);
    }
  }

  Future<List<double>> _runBeatDetection({bool dropMarkers = false}) async {
    final target = widget.activeAudioPath ?? widget.activeVideoPath;
    if (widget.isProcessing || target == null || !File(target).existsSync()) {
      widget.onStatusUpdate(false, 'Add an Audio or Video clip to Timeline first.', 0.0);
      return const [];
    }
    widget.onStatusUpdate(true, 'Offline Beat Detector: Analyzing music rhythm...', 0.15);
    try {
      final res = await OfflineAiService.detectAudioBeats(
        target,
        sensitivity: _beatSensitivity,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      if (mounted) {
        setState(() {
          _detectedBpm = res.bpm;
          _detectedBeats = res.beatsSec;
        });
      }
      final step = _beatsPerCut.clamp(1, 16);
      final chosenTimes = <double>[];
      for (int i = 0; i < res.beatsSec.length; i += step) {
        chosenTimes.add(res.beatsSec[i]);
      }

      widget.onStatusUpdate(
        false,
        'Detected ${res.beatsSec.length} beats (~${res.bpm.round()} BPM)!',
        1.0,
      );
      if (dropMarkers && chosenTimes.isNotEmpty) {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        final markers = <TimelineMarker>[
          for (int i = 0; i < chosenTimes.length; i++)
            TimelineMarker(
              id: 'beat_${stamp}_$i',
              timeSec: chosenTimes[i],
              label: 'Beat ${i + 1}',
              note: '${res.bpm.round()} BPM (Every ${step}B)',
              colorHex: '#EC4899',
            ),
        ];
        widget.onAddTimelineMarkers(
          markers,
          statusPrefix: 'Beat Markers (${res.bpm.round()} BPM)',
          replaceExistingBeatMarkers: true,
        );
      }
      return chosenTimes;
    } catch (e) {
      widget.onStatusUpdate(false, 'Beat Detection error: $e', 0.0);
      return const [];
    }
  }

  /// Auto-Cut active V1 video directly on Beat Markers (detects & marks beats first if none exist!)
  Future<void> _runAutoCutOnBeatMarkers() async {
    if (widget.isProcessing) return;
    List<double> beatTimes = _timelineBeatMarkerTimes;
    if (beatTimes.isEmpty) {
      beatTimes = await _runBeatDetection(dropMarkers: true);
    }
    if (beatTimes.isEmpty) return;
    widget.onAutoCutVideoOnBeats(
      beatTimes,
      addBeatFlash: _addBeatFlashTransition,
    );
  }

  /// Syncs multiple V1 clips/photos onto Beat Markers (detects & marks beats first if none exist!)
  Future<void> _runSyncClipsToBeatMarkers() async {
    if (widget.isProcessing) return;
    final markerBeats = _timelineBeatMarkerTimes;
    if (markerBeats.length >= 2) {
      widget.onAutoBeatSyncV1Clips(markerBeats, 1);
      return;
    }
    final detected = await _runBeatDetection(dropMarkers: true);
    if (detected.length >= 2) {
      widget.onAutoBeatSyncV1Clips(detected, 1);
    }
  }

  Future<void> _runOfflineUpscale() async {
    final vid = widget.activeVideoPath;
    if (widget.isProcessing || vid == null || !File(vid).existsSync()) {
      widget.onStatusUpdate(false, 'Select a V1 video clip first.', 0.0);
      return;
    }
    final useNeural = _upscaleEngineMode == 'neural';
    widget.onStatusUpdate(
      true,
      useNeural
          ? 'Starting Neural ${_upscaleFactor}x AI Upscale...'
          : 'Starting Fast CPU ${_upscaleFactor}x Video Enhance...',
      0.06,
    );
    try {
      final res = await OfflineAiService.upscaleVideoOffline(
        vid,
        scaleFactor: _upscaleFactor,
        useRealEsrganIfInstalled: useNeural,
        autoFallbackToCpu: _upscaleAutoCpuFallback,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      widget.onOutputReady(res.outputPath);
      await widget.onVideoReady(
        res.outputPath,
        replaceInPlace: _upscaleReplaceInPlace,
      );
      widget.onStatusUpdate(
        false,
        'Upscaled (${res.engineUsed}): ${p.basename(res.outputPath)}',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Upscale error: $e', 0.0);
    }
  }

  Widget _tabPill(int idx, IconData icon, String label) {
    final active = _subTab == idx;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _subTab = idx),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 4.5, horizontal: 2),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF06B6D4).withAlpha(42)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? const Color(0xFF22D3EE) : Colors.transparent,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 13,
                  color: active ? const Color(0xFF67E8F9) : Colors.white54),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.2,
                  fontWeight: active ? FontWeight.bold : FontWeight.w500,
                  color: active ? Colors.white : Colors.white60,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextCutTab(StudioThemePalette th) {
    final caps = widget.captions;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Descript-Style Text Editing: Click any sentence or auto-detect fillers/retakes, then cut them out of your video in 1 click!',
          style: TextStyle(fontSize: 10.5, color: Colors.white60, height: 1.35),
        ),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed:
                    widget.isProcessing ? null : _ensureCaptionsAndScanFillers,
                icon: const Icon(Icons.auto_fix_high_rounded,
                    size: 13.5, color: Color(0xFFFACC15)),
                label: Text(
                  caps.isEmpty ? 'Transcribe & Scan' : 'Auto-Select Fillers',
                  style: const TextStyle(fontSize: 10.5),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: (widget.isProcessing || _cutCaptionIds.isEmpty)
                    ? null
                    : _applySelectedTextCuts,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.content_cut_rounded, size: 13.5),
                label: Text(
                  'Cut Selected (${_cutCaptionIds.length})',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        if (caps.isEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: th.border),
            ),
            child: const Text(
              'No captions on C1 yet. Click "Transcribe & Scan" above (uses Offline Whisper) to load your clickable video script!',
              style: TextStyle(fontSize: 10.5, color: Colors.white54),
            ),
          )
        else
          Container(
            height: 155,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: th.border),
            ),
            child: ListView.separated(
              itemCount: caps.length,
              separatorBuilder: (_, __) => const SizedBox(height: 4),
              itemBuilder: (_, i) {
                final c = caps[i];
                final marked = _cutCaptionIds.contains(c.id);
                final reason = _fillerReasons[c.id];
                return InkWell(
                  onTap: () {
                    setState(() {
                      if (marked) {
                        _cutCaptionIds.remove(c.id);
                      } else {
                        _cutCaptionIds.add(c.id);
                      }
                    });
                    widget.onSeekTo(c.startSec + 0.02);
                  },
                  borderRadius: BorderRadius.circular(5),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: marked
                          ? const Color(0xFFEF4444).withAlpha(36)
                          : th.bgSurface,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(
                        color: marked
                            ? const Color(0xFFF87171)
                            : Colors.white.withAlpha(14),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          marked
                              ? Icons.content_cut_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 13,
                          color: marked
                              ? const Color(0xFFF87171)
                              : Colors.white38,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _fmtSec(c.startSec),
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontFamily: 'Consolas',
                            color: Color(0xFF67E8F9),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            c.text.replaceAll('\n', ' '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.8,
                              decoration: marked
                                  ? TextDecoration.lineThrough
                                  : TextDecoration.none,
                              color: marked ? Colors.white54 : Colors.white,
                            ),
                          ),
                        ),
                        if (reason != null) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFACC15).withAlpha(35),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              reason,
                              style: const TextStyle(
                                fontSize: 8.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFFACC15),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildPodcastBrainTab(StudioThemePalette th) {
    final llmReady = OfflineAiService.isLocalLlmReady;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: (llmReady
                    ? const Color(0xFF22C55E)
                    : const Color(0xFF06B6D4))
                .withAlpha(24),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: (llmReady
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFF22D3EE))
                  .withAlpha(95),
            ),
          ),
          child: Row(
            children: [
              Icon(
                llmReady ? Icons.memory_rounded : Icons.bolt_rounded,
                size: 13.5,
                color: llmReady
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFF67E8F9),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  llmReady
                      ? 'Local Qwen 2.5 3B LLM Active (100% Offline!)'
                      : 'Instant Offline Mode (Download Qwen 3B in Models for Deep LLM)',
                  style: const TextStyle(fontSize: 10, color: Colors.white70),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: widget.isProcessing ? null : _runAutoChapters,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0891B2),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.bookmarks_rounded, size: 13.5),
                label: const Text('Auto Chapters',
                    style:
                        TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: widget.isProcessing ? null : _runFindViralClips,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFA855F7),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.local_fire_department_rounded,
                    size: 13.5),
                label: const Text('Find Viral Shorts',
                    style:
                        TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              ),
            ),
          ],
        ),
        if (_viralClips.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            constraints: const BoxConstraints(maxHeight: 165),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: th.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: th.border),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: _viralClips.length,
              separatorBuilder: (_, __) => const SizedBox(height: 5),
              itemBuilder: (_, i) {
                final vc = _viralClips[i];
                return Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: th.bgSurface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                        color: const Color(0xFFA855F7).withAlpha(90)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E).withAlpha(42),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '${vc.hookScore}%',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                fontFamily: 'Consolas',
                                color: Color(0xFF4ADE80),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              vc.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          Text(
                            '${_fmtSec(vc.startSec)}–${_fmtSec(vc.endSec)}',
                            style: const TextStyle(
                              fontSize: 9.5,
                              fontFamily: 'Consolas',
                              color: Color(0xFF67E8F9),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        vc.reason,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white54),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          OutlinedButton(
                            onPressed: () => widget.onSeekTo(vc.startSec),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 7, vertical: 2),
                              minimumSize: Size.zero,
                            ),
                            child: const Text('Preview',
                                style: TextStyle(fontSize: 9.5)),
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: widget.isProcessing
                                  ? null
                                  : () => widget.onCreateViralShortSequence(
                                        title: 'Short ${i + 1}: ${vc.title}',
                                        startSec: vc.startSec,
                                        endSec: vc.endSec,
                                      ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF06B6D4),
                                foregroundColor: Colors.black,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                minimumSize: Size.zero,
                              ),
                              icon: const Icon(Icons.smartphone_rounded,
                                  size: 12),
                              label: const Text('Open 9:16 Short Tab',
                                  style: TextStyle(
                                      fontSize: 9.8,
                                      fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ],
    );
  }

  /// Dedicated Neural Vocal/Music Stem Separator + Remove Audio Only + Remove Video Only Tab!
  Widget _buildStemsAndStripTab(StudioThemePalette th) {
    final neuralReady = OfflineAiService.isNeuralStemReady;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Status Banner + Quick Download Trigger if not yet installed
        InkWell(
          onTap: (!neuralReady && !widget.isProcessing)
              ? _showModelManagerDialog
              : null,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
            decoration: BoxDecoration(
              color: (neuralReady
                      ? const Color(0xFF22C55E)
                      : const Color(0xFFF59E0B))
                  .withAlpha(24),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: (neuralReady
                        ? const Color(0xFF4ADE80)
                        : const Color(0xFFFBBF24))
                    .withAlpha(110),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  neuralReady
                      ? Icons.auto_awesome_rounded
                      : Icons.download_for_offline_rounded,
                  size: 13.5,
                  color: neuralReady
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFFFBBF24),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    neuralReady
                        ? 'UVR MDX-Net Neural AI Ready (Studio Vocal & Music Separation)'
                        : 'Fast DSP Mode — Click here to download UVR MDX-Net (~55 MB) for Neural AI',
                    style: const TextStyle(fontSize: 9.8, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        // 1. Neural Vocal & Music Removal (Remove Music / Remove Vocals)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.spatial_audio_off_rounded,
                      size: 13.5, color: Color(0xFF4ADE80)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Neural Vocal / Music Separator',
                      style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _runStemSplit('vocals'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF16A34A),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 8),
                      ),
                      icon: const Icon(Icons.record_voice_over_rounded,
                          size: 13),
                      label: const Text('Remove Music\n(Vocals Only)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 9.6,
                              height: 1.15,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _runStemSplit('instrumental'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0891B2),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 8),
                      ),
                      icon: const Icon(Icons.music_note_rounded, size: 13),
                      label: const Text('Remove Vocals\n(Music Only)',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 9.6,
                              height: 1.15,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              StudioCompactToggle(
                label: 'Apply Directly to Video (Replace Audio)',
                subtitle: 'OFF = adds separated .WAV stem onto A2 track',
                value: _applyStemDirectlyToVideo,
                activeColor: const Color(0xFF22C55E),
                enabled: !widget.isProcessing,
                onChanged: (v) =>
                    setState(() => _applyStemDirectlyToVideo = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. Instant Lossless Media Track Stripping (Remove Audio Only / Remove Video Only)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.layers_clear_rounded,
                      size: 13.5, color: Color(0xFFF97316)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Quick Stream Strip (1-Click)',
                      style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          widget.isProcessing ? null : _runRemoveAudioOnly,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFFB923C),
                        side: BorderSide(
                            color: const Color(0xFFF97316).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                      ),
                      icon: const Icon(Icons.volume_off_rounded, size: 13),
                      label: const Text('Remove Audio\n(Silent Video)',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 9.5, height: 1.15)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed:
                          widget.isProcessing ? null : _runRemoveVideoOnly,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFC084FC),
                        side: BorderSide(
                            color: const Color(0xFFA855F7).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 7),
                      ),
                      icon: const Icon(Icons.videocam_off_rounded, size: 13),
                      label: const Text('Remove Video\n(Audio Only)',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 9.5, height: 1.15)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              StudioCompactToggle(
                label: 'Delete V1 Video when keeping Audio Only',
                value: _removeVideoClipOnAudioOnly,
                activeColor: const Color(0xFFA855F7),
                enabled: !widget.isProcessing,
                onChanged: (v) =>
                    setState(() => _removeVideoClipOnAudioOnly = v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBeatAndTrackTab(StudioThemePalette th) {
    final tlBeatCount = _timelineBeatMarkerTimes.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Auto Beat Markers + Auto-Edit on Beat Markers
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFEC4899).withAlpha(90)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.graphic_eq_rounded,
                      size: 14, color: Color(0xFFEC4899)),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Beat Markers & Auto Beat Edit',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  if (_detectedBpm > 0 || tlBeatCount > 0)
                    Text(
                      _detectedBpm > 0
                          ? '${_detectedBpm.round()} BPM • $tlBeatCount mk'
                          : '$tlBeatCount Beat Markers',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontFamily: 'Consolas',
                        color: Color(0xFFF472B6),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),

              // Beat Cadence Picker (Every 1 Beat, 2B, 4B, 8B)
              Row(
                children: [
                  const Text('Every:',
                      style: TextStyle(fontSize: 10, color: Colors.white60)),
                  const SizedBox(width: 5),
                  for (final b in const [1, 2, 4, 8])
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: InkWell(
                          onTap: widget.isProcessing
                              ? null
                              : () => setState(() => _beatsPerCut = b),
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 3.5),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: _beatsPerCut == b
                                  ? const Color(0xFFEC4899).withAlpha(55)
                                  : th.bgSurface,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: _beatsPerCut == b
                                    ? const Color(0xFFF472B6)
                                    : th.border,
                              ),
                            ),
                            child: Text(
                              b == 1 ? '1B (All)' : '${b}B',
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: _beatsPerCut == b
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                color: _beatsPerCut == b
                                    ? Colors.white
                                    : Colors.white60,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  const Text('Sensitivity',
                      style: TextStyle(fontSize: 9.8, color: Colors.white60)),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.2,
                        thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 4.5),
                      ),
                      child: Slider(
                        value: _beatSensitivity,
                        min: 0.25,
                        max: 0.90,
                        activeColor: const Color(0xFFEC4899),
                        onChanged: widget.isProcessing
                            ? null
                            : (v) => setState(() => _beatSensitivity = v),
                      ),
                    ),
                  ),
                  Text(
                    '${(_beatSensitivity * 100).round()}%',
                    style: const TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'Consolas',
                      color: Color(0xFFF472B6),
                    ),
                  ),
                ],
              ),

              // Step 1: Mark Every Beat on Timeline
              ElevatedButton.icon(
                onPressed: widget.isProcessing
                    ? null
                    : () => _runBeatDetection(dropMarkers: true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFDB2777),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.bookmark_add_rounded, size: 14),
                label: Text(
                  _beatsPerCut == 1
                      ? '1. Mark Every Beat on Timeline'
                      : '1. Drop Beat Markers (Every $_beatsPerCut Beats)',
                  style: const TextStyle(
                      fontSize: 10.5, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(height: 6),

              // Step 2: Auto-Edit on Beat Markers (Split Single Video OR Sync Multi-Clips)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : _runAutoCutOnBeatMarkers,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFFF9A8D4),
                        side: BorderSide(
                            color: const Color(0xFFEC4899).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 6),
                      ),
                      icon: const Icon(Icons.content_cut_rounded, size: 12.5),
                      label: const Text('Auto-Cut Video\non Beats',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 9.5, height: 1.15)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : _runSyncClipsToBeatMarkers,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF67E8F9),
                        side: BorderSide(
                            color: const Color(0xFF06B6D4).withAlpha(140)),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 6),
                      ),
                      icon: const Icon(Icons.flash_on_rounded, size: 12.5),
                      label: const Text('Sync Clips/Photos\nto Beats',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 9.5, height: 1.15)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              StudioCompactToggle(
                label: 'Add Crisp Flash Transition on Beat Cuts',
                value: _addBeatFlashTransition,
                activeColor: const Color(0xFFEC4899),
                enabled: !widget.isProcessing,
                onChanged: (v) =>
                    setState(() => _addBeatFlashTransition = v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),

        // 2. Dynamic Face-Tracking Auto-Reframe 2.0
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: th.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.face_retouching_natural_rounded,
                      size: 14, color: Color(0xFF22D3EE)),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Dynamic Face-Tracking Reframe 2.0',
                      style: TextStyle(
                          fontSize: 10.8,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _reframeRatio,
                      isDense: true,
                      dropdownColor: th.bgPanel,
                      style: const TextStyle(fontSize: 11, color: Colors.white),
                      decoration: const InputDecoration(
                          labelText: 'Format', isDense: true),
                      items: const [
                        DropdownMenuItem(
                            value: '9:16', child: Text('9:16 Reels/Shorts')),
                        DropdownMenuItem(
                            value: '1:1', child: Text('1:1 Square')),
                      ],
                      onChanged: widget.isProcessing
                          ? null
                          : (v) => setState(() => _reframeRatio = v ?? '9:16'),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    onPressed:
                        widget.isProcessing ? null : _runFaceTrackReframe,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF06B6D4),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 9),
                    ),
                    icon: const Icon(Icons.center_focus_strong_rounded,
                        size: 14),
                    label: const Text('Track Face',
                        style: TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              StudioCompactToggle(
                label: 'Replace Clip In-Place on V1',
                value: _reframeReplaceInPlace,
                activeColor: const Color(0xFF06B6D4),
                enabled: !widget.isProcessing,
                onChanged: (v) => setState(() => _reframeReplaceInPlace = v),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUpscaleTab(StudioThemePalette th) {
    final esrganReady = OfflineAiService.isModelInstalled('realesrgan_vulkan');
    final isNeuralMode = _upscaleEngineMode == 'neural';

    Widget modeChip({
      required String id,
      required IconData icon,
      required String title,
      required String sub,
      required Color accent,
    }) {
      final active = _upscaleEngineMode == id;
      return Expanded(
        child: InkWell(
          onTap: widget.isProcessing
              ? null
              : () => setState(() => _upscaleEngineMode = id),
          borderRadius: BorderRadius.circular(7),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
            decoration: BoxDecoration(
              color: active ? accent.withAlpha(38) : th.bgInput,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(
                color: active ? accent : th.border,
                width: active ? 1.2 : 0.9,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, size: 13, color: active ? accent : Colors.white54),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.bold,
                          color: active ? Colors.white : Colors.white70,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  sub,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 8.8, color: Colors.white54),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1-Click Engine Switch: Neural AI (GPU/Vulkan) vs Fast CPU Mode (Intel/Any PC)
        Row(
          children: [
            modeChip(
              id: 'neural',
              icon: Icons.auto_awesome_rounded,
              title: 'Neural AI (GPU)',
              sub: esrganReady ? 'Real-ESRGAN • Best 5–30s' : 'Download ~42 MB',
              accent: const Color(0xFF22C55E),
            ),
            const SizedBox(width: 6),
            modeChip(
              id: 'fast_cpu',
              icon: Icons.speed_rounded,
              title: 'Fast CPU Mode',
              sub: 'Intel/Any PC • Long Videos',
              accent: const Color(0xFF06B6D4),
            ),
          ],
        ),
        const SizedBox(height: 7),

        // Status Banner
        InkWell(
          onTap: (isNeuralMode && !esrganReady && !widget.isProcessing)
              ? _showModelManagerDialog
              : null,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
            decoration: BoxDecoration(
              color: (!isNeuralMode
                      ? const Color(0xFF06B6D4)
                      : (esrganReady
                          ? const Color(0xFF22C55E)
                          : const Color(0xFFF59E0B)))
                  .withAlpha(24),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: (!isNeuralMode
                        ? const Color(0xFF22D3EE)
                        : (esrganReady
                            ? const Color(0xFF4ADE80)
                            : const Color(0xFFFBBF24)))
                    .withAlpha(110),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  !isNeuralMode
                      ? Icons.memory_rounded
                      : (esrganReady
                          ? Icons.high_quality_rounded
                          : Icons.download_for_offline_rounded),
                  size: 13.5,
                  color: !isNeuralMode
                      ? const Color(0xFF67E8F9)
                      : (esrganReady
                          ? const Color(0xFF4ADE80)
                          : const Color(0xFFFBBF24)),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    !isNeuralMode
                        ? 'Fast CPU Mode: Denoise + Lanczos + Crisp Detail (Runs super fast on Intel laptops!)'
                        : (esrganReady
                            ? 'Real-ESRGAN Vulkan Ready (NVIDIA / AMD / Intel iGPU • Auto CPU Fallback ON)'
                            : 'Real-ESRGAN not installed — click here to download (~42 MB) or use Fast CPU Mode'),
                    style: const TextStyle(fontSize: 9.8, color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),

        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<int>(
                value: _upscaleFactor,
                isDense: true,
                dropdownColor: th.bgPanel,
                style: const TextStyle(fontSize: 11.5, color: Colors.white),
                decoration: const InputDecoration(
                    labelText: 'Upscale Factor', isDense: true),
                items: const [
                  DropdownMenuItem(value: 2, child: Text('2x HD / 1080p–4K')),
                  DropdownMenuItem(value: 4, child: Text('4x Ultra 4K')),
                ],
                onChanged: widget.isProcessing
                    ? null
                    : (v) => setState(() => _upscaleFactor = v ?? 2),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: widget.isProcessing ? null : _runOfflineUpscale,
              style: ElevatedButton.styleFrom(
                backgroundColor: isNeuralMode
                    ? const Color(0xFF22C55E)
                    : const Color(0xFF06B6D4),
                foregroundColor: Colors.black,
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              ),
              icon: Icon(
                isNeuralMode ? Icons.hd_rounded : Icons.speed_rounded,
                size: 15,
              ),
              label: Text(
                isNeuralMode && esrganReady
                    ? 'AI Upscale ${_upscaleFactor}x'
                    : 'Fast Enhance ${_upscaleFactor}x',
                style: const TextStyle(
                    fontSize: 10.8, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        if (isNeuralMode)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: StudioCompactToggle(
              label: 'Auto-Fallback to Fast CPU on GPU Error',
              subtitle: 'Never crashes if Vulkan driver is missing/unsupported',
              value: _upscaleAutoCpuFallback,
              activeColor: const Color(0xFF06B6D4),
              enabled: !widget.isProcessing,
              onChanged: (v) => setState(() => _upscaleAutoCpuFallback = v),
            ),
          ),
        StudioCompactToggle(
          label: 'Replace Clip In-Place on V1',
          subtitle: 'OFF = adds enhanced file to Resources & Timeline',
          value: _upscaleReplaceInPlace,
          activeColor: const Color(0xFF22C55E),
          enabled: !widget.isProcessing,
          onChanged: (v) => setState(() => _upscaleReplaceInPlace = v),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final installedCount = OfflineAiService.installedModelsCount;
    final totalModels = OfflineAiService.allModels.length;

    return Container(
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF06B6D4).withAlpha(90)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // COLLAPSIBLE CARD HEADER + ON-DEMAND MODELS BUTTON
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(10),
              bottom: Radius.circular(_expanded ? 0 : 10),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: th.bgHeader,
                borderRadius: BorderRadius.vertical(
                  top: const Radius.circular(10),
                  bottom: Radius.circular(_expanded ? 0 : 10),
                ),
                border: _expanded
                    ? Border(bottom: BorderSide(color: th.border))
                    : null,
              ),
              child: Row(
                children: [
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: Colors.white60,
                  ),
                  const SizedBox(width: 4),
                  const Icon(Icons.psychology_rounded,
                      size: 15, color: Color(0xFF22D3EE)),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Offline Open-Source AI Suite',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF67E8F9),
                      ),
                    ),
                  ),
                  Tooltip(
                    message:
                        'On-Demand Offline AI Models Manager ($installedCount/$totalModels installed)',
                    child: InkWell(
                      onTap: widget.isProcessing
                          ? null
                          : _showModelManagerDialog,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF06B6D4).withAlpha(32),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                              color: const Color(0xFF22D3EE).withAlpha(135)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.download_for_offline_rounded,
                                size: 12, color: Color(0xFF67E8F9)),
                            const SizedBox(width: 4),
                            Text(
                              'Models ($installedCount/$totalModels)',
                              style: const TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF67E8F9),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          if (_expanded)
            Padding(
              padding: const EdgeInsets.all(9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 5 COMPACT STACKED SUB-TABS
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: th.border),
                    ),
                    child: Row(
                      children: [
                        _tabPill(0, Icons.content_cut_rounded, 'Text'),
                        _tabPill(1, Icons.auto_awesome_rounded, 'Brain'),
                        _tabPill(2, Icons.spatial_audio_off_rounded, 'Stems'),
                        _tabPill(3, Icons.graphic_eq_rounded, 'Beat/Trk'),
                        _tabPill(4, Icons.hd_rounded, 'Upscale'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 9),
                  if (_subTab == 0) _buildTextCutTab(th),
                  if (_subTab == 1) _buildPodcastBrainTab(th),
                  if (_subTab == 2) _buildStemsAndStripTab(th),
                  if (_subTab == 3) _buildBeatAndTrackTab(th),
                  if (_subTab == 4) _buildUpscaleTab(th),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
