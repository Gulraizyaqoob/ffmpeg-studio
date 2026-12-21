import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/offline_ai_service.dart';
import 'color_picker_dialog.dart';

/// Compact, On-Demand 100% Offline Open-Source AI Studio Card for the AI Tools Tab:
/// - Text-Based Video Editing (Descript Style + Auto Filler/Retake Detector)
/// - Local AI Podcast Brain (Auto YouTube Chapters + Viral Shorts/Reels Finder)
/// - Dynamic Face-Tracking Auto-Reframe 2.0 (Moving 9:16 / 1:1 Crop)
/// - Music Stem Separator (Vocals / Instrumental) + Auto Beat-Sync Markers & Cuts
/// - Offline Real-ESRGAN Vulkan GPU Video Upscaler (2x / 4x)
/// - Built-in On-Demand Model Manager (keeps installer lightweight!)
class OfflineAiStudioCard extends StatefulWidget {
  final bool isProcessing;
  final String? activeVideoPath;
  final String? activeAudioPath;
  final double totalDurationSec;
  final List<CaptionItem> captions;
  final Future<List<CaptionItem>> Function() onEnsureTranscript;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final void Function(List<({double start, double end})> cutRanges)
      onApplyTextCuts;
  final void Function(List<TimelineMarker> markers, {String statusPrefix})
      onAddTimelineMarkers;
  final Future<void> Function({
    required String title,
    required double startSec,
    required double endSec,
  }) onCreateViralShortSequence;
  final void Function(List<double> beatsSec, int beatsPerCut)
      onAutoBeatSyncV1Clips;
  final Future<void> Function(String videoPath, {bool replaceInPlace})
      onVideoReady;
  final Future<void> Function(String audioPath) onAudioReady;
  final void Function(String outputPath) onOutputReady;
  final void Function(double sec) onSeekTo;

  const OfflineAiStudioCard({
    super.key,
    required this.isProcessing,
    required this.activeVideoPath,
    this.activeAudioPath,
    required this.totalDurationSec,
    required this.captions,
    required this.onEnsureTranscript,
    required this.onStatusUpdate,
    required this.onApplyTextCuts,
    required this.onAddTimelineMarkers,
    required this.onCreateViralShortSequence,
    required this.onAutoBeatSyncV1Clips,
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
  int _subTab = 0; // 0: Text Cut, 1: Brain, 2: Track & Beat, 3: Upscale

  // Text-Based Editing State
  final Set<String> _cutCaptionIds = {};
  final Map<String, String> _fillerReasons = {};

  // Offline Podcast Brain State
  List<OfflineViralClip> _viralClips = const [];

  // Face-Track Reframe + Beat-Sync State
  String _reframeRatio = '9:16';
  bool _reframeReplaceInPlace = true;
  double _detectedBpm = 0.0;
  List<double> _detectedBeats = const [];
  int _beatsPerCut = 4;

  // Upscaler State
  int _upscaleFactor = 2;
  bool _upscaleReplaceInPlace = false;

  String _fmtSec(double s) {
    final total = s.clamp(0.0, 359999.0).round();
    final m = total ~/ 60;
    final r = total % 60;
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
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
            width: 520,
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
                    final installed = OfflineAiService.isModelInstalled(spec.id);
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
                                        borderRadius: BorderRadius.circular(4),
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
                                          OfflineAiService.deleteModel(spec.id);
                                          setDlg(() {
                                            dlStatus =
                                                'Removed ${spec.name} from disk.';
                                          });
                                          if (mounted) setState(() {});
                                        },
                                  icon: const Icon(Icons.delete_outline_rounded,
                                      size: 16, color: Colors.redAccent),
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

  Future<void> _runBeatDetection({bool dropMarkers = false}) async {
    final target = widget.activeAudioPath ?? widget.activeVideoPath;
    if (widget.isProcessing || target == null || !File(target).existsSync()) {
      widget.onStatusUpdate(false, 'Add an Audio or Video clip to Timeline first.', 0.0);
      return;
    }
    widget.onStatusUpdate(true, 'Offline Beat Detector: Analyzing music rhythm...', 0.15);
    try {
      final res = await OfflineAiService.detectAudioBeats(
        target,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      if (mounted) {
        setState(() {
          _detectedBpm = res.bpm;
          _detectedBeats = res.beatsSec;
        });
      }
      widget.onStatusUpdate(
        false,
        'Detected ${res.beatsSec.length} beats (~${res.bpm.round()} BPM)!',
        1.0,
      );
      if (dropMarkers && res.beatsSec.isNotEmpty) {
        final stamp = DateTime.now().microsecondsSinceEpoch;
        final markers = <TimelineMarker>[];
        for (int i = 0; i < res.beatsSec.length; i += _beatsPerCut) {
          markers.add(TimelineMarker(
            id: 'beat_${stamp}_$i',
            timeSec: res.beatsSec[i],
            label: 'Beat ${(i ~/ _beatsPerCut) + 1}',
            note: '${res.bpm.round()} BPM',
            colorHex: '#EC4899',
          ));
        }
        widget.onAddTimelineMarkers(
          markers,
          statusPrefix: 'Beat Markers (${res.bpm.round()} BPM)',
        );
      }
    } catch (e) {
      widget.onStatusUpdate(false, 'Beat Detection error: $e', 0.0);
    }
  }

  Future<void> _runStemSplit(String stemMode) async {
    final target = widget.activeAudioPath ?? widget.activeVideoPath;
    if (widget.isProcessing || target == null || !File(target).existsSync()) {
      widget.onStatusUpdate(false, 'Add an Audio or Video clip to Timeline first.', 0.0);
      return;
    }
    widget.onStatusUpdate(
      true,
      stemMode == 'vocals'
          ? 'Extracting Vocals stem offline...'
          : 'Extracting Instrumental stem offline...',
      0.20,
    );
    try {
      final res = await OfflineAiService.separateMusicStem(
        target,
        stemMode: stemMode,
        onProgress: (msg, pVal) => widget.onStatusUpdate(true, msg, pVal),
      );
      widget.onOutputReady(res.outputPath);
      await widget.onAudioReady(res.outputPath);
      widget.onStatusUpdate(
        false,
        '${stemMode == "vocals" ? "Vocals" : "Instrumental"} stem added to Timeline (${p.basename(res.outputPath)})!',
        1.0,
      );
    } catch (e) {
      widget.onStatusUpdate(false, 'Stem Separation error: $e', 0.0);
    }
  }

  Future<void> _runOfflineUpscale() async {
    final vid = widget.activeVideoPath;
    if (widget.isProcessing || vid == null || !File(vid).existsSync()) {
      widget.onStatusUpdate(false, 'Select a V1 video clip first.', 0.0);
      return;
    }
    widget.onStatusUpdate(
      true,
      'Starting Offline ${_upscaleFactor}x AI Upscale...',
      0.06,
    );
    try {
      final res = await OfflineAiService.upscaleVideoOffline(
        vid,
        scaleFactor: _upscaleFactor,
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
          padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 3),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF06B6D4).withAlpha(42)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: active ? const Color(0xFF22D3EE) : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 11.5,
                  color: active ? const Color(0xFF67E8F9) : Colors.white54),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 9.8,
                    fontWeight: active ? FontWeight.bold : FontWeight.w500,
                    color: active ? Colors.white : Colors.white60,
                  ),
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

  Widget _buildTrackAndBeatTab(StudioThemePalette th) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Dynamic Face-Tracking Auto-Reframe 2.0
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
                          fontSize: 11,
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
                        DropdownMenuItem(value: '1:1', child: Text('1:1 Square')),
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
        const SizedBox(height: 8),

        // 2. Auto Beat-Sync + Music Stem Separator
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
              Row(
                children: [
                  const Icon(Icons.music_note_rounded,
                      size: 14, color: Color(0xFFEC4899)),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Beat-Sync & Music Stem Split',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                  ),
                  if (_detectedBpm > 0)
                    Text(
                      '${_detectedBpm.round()} BPM • ${_detectedBeats.length} beats',
                      style: const TextStyle(
                        fontSize: 9.5,
                        fontFamily: 'Consolas',
                        color: Color(0xFFF472B6),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _runBeatDetection(dropMarkers: true),
                      icon: const Icon(Icons.bookmark_add_rounded,
                          size: 13, color: Color(0xFFF472B6)),
                      label: const Text('Drop Beat Markers',
                          style: TextStyle(fontSize: 10)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () async {
                              if (_detectedBeats.isEmpty) {
                                await _runBeatDetection(dropMarkers: false);
                              }
                              if (_detectedBeats.isNotEmpty) {
                                widget.onAutoBeatSyncV1Clips(
                                    _detectedBeats, _beatsPerCut);
                              }
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEC4899),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.flash_on_rounded, size: 13),
                      label: Text('Snap Cuts ($_beatsPerCut B)',
                          style: const TextStyle(
                              fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _runStemSplit('vocals'),
                      icon: const Icon(Icons.record_voice_over_rounded,
                          size: 13, color: Color(0xFF4ADE80)),
                      label: const Text('Vocals Only',
                          style: TextStyle(fontSize: 10)),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: widget.isProcessing
                          ? null
                          : () => _runStemSplit('instrumental'),
                      icon: const Icon(Icons.piano_rounded,
                          size: 13, color: Color(0xFF67E8F9)),
                      label: const Text('Music Only (No Vocal)',
                          style: TextStyle(fontSize: 10)),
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

  Widget _buildUpscaleTab(StudioThemePalette th) {
    final esrganReady = OfflineAiService.isModelInstalled('realesrgan_vulkan');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: (esrganReady
                    ? const Color(0xFF22C55E)
                    : const Color(0xFFF59E0B))
                .withAlpha(24),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: (esrganReady
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFFFBBF24))
                  .withAlpha(110),
            ),
          ),
          child: Row(
            children: [
              Icon(
                esrganReady
                    ? Icons.high_quality_rounded
                    : Icons.download_for_offline_rounded,
                size: 14,
                color: esrganReady
                    ? const Color(0xFF4ADE80)
                    : const Color(0xFFFBBF24),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  esrganReady
                      ? 'Real-ESRGAN Vulkan GPU Ready (100% Offline Neural AI!)'
                      : 'Fast Detail Mode active — click "Models" to download Real-ESRGAN (~42 MB) for Neural GPU AI',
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
                backgroundColor: const Color(0xFF22C55E),
                foregroundColor: Colors.black,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              ),
              icon: const Icon(Icons.hd_rounded, size: 15),
              label: Text(
                esrganReady ? 'AI Upscale ${_upscaleFactor}x' : 'Upscale ${_upscaleFactor}x',
                style: const TextStyle(
                    fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        StudioCompactToggle(
          label: 'Replace Clip In-Place on V1',
          subtitle: 'OFF = adds upscaled file to Resources & Timeline',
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
                  // 4 COMPACT SUB-TABS
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: th.bgInput,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: th.border),
                    ),
                    child: Row(
                      children: [
                        _tabPill(0, Icons.content_cut_rounded, 'Text Cut'),
                        _tabPill(1, Icons.auto_awesome_rounded, 'Brain'),
                        _tabPill(2, Icons.graphic_eq_rounded, 'Track/Beat'),
                        _tabPill(3, Icons.hd_rounded, 'Upscale'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 9),
                  if (_subTab == 0) _buildTextCutTab(th),
                  if (_subTab == 1) _buildPodcastBrainTab(th),
                  if (_subTab == 2) _buildTrackAndBeatTab(th),
                  if (_subTab == 3) _buildUpscaleTab(th),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
