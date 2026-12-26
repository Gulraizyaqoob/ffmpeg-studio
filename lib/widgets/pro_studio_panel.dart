import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import '../services/ffmpeg_service.dart';
import '../services/pro_studio_service.dart';
import 'color_picker_dialog.dart';
import 'pro_thumbnail_dialog.dart';

/// Complete 12-Feature Pro Studio Panel for the Pro Tab!
class ProStudioPanel extends StatefulWidget {
  final bool isProcessing;
  final bool hasVideos;
  final String? activeVideoPath;
  final String activeVideoName;
  final double currentSec;
  final String aspectRatioMode;
  final List<VideoClipItem> clips;
  final List<TimelineMarker> markers;
  final List<CaptionItem> captions;
  final TimelineLayer? selectedLayer;
  final bool proxyModeEnabled;
  final int proxiedClipsCount;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String outputPath, {required bool replaceActiveClip})
      onVideoOutputReady;
  final void Function(String imagePath) onThumbnailSaved;
  final void Function(List<({double timeSec, double x, double y})> trackPoints)
      onApplyMotionTrackToSelectedLayer;
  final void Function(List<double> sceneSecs, {required bool splitClips})
      onApplyDetectedScenes;
  final Future<void> Function({required int proxyHeight}) onGenerateProxies;
  final Future<void> Function(bool enabled) onToggleProxyMode;
  final VoidCallback onClearProxyCache;
  final Future<void> Function({
    required List<String> ratios,
    required int targetHeight,
  }) onBatchMultiRatioExport;

  const ProStudioPanel({
    super.key,
    required this.isProcessing,
    required this.hasVideos,
    required this.activeVideoPath,
    required this.activeVideoName,
    required this.currentSec,
    required this.aspectRatioMode,
    required this.clips,
    required this.markers,
    required this.captions,
    required this.selectedLayer,
    required this.proxyModeEnabled,
    required this.proxiedClipsCount,
    required this.onStatusUpdate,
    required this.onVideoOutputReady,
    required this.onThumbnailSaved,
    required this.onApplyMotionTrackToSelectedLayer,
    required this.onApplyDetectedScenes,
    required this.onGenerateProxies,
    required this.onToggleProxyMode,
    required this.onClearProxyCache,
    required this.onBatchMultiRatioExport,
  });

  @override
  State<ProStudioPanel> createState() => _ProStudioPanelState();
}

class _ProStudioPanelState extends State<ProStudioPanel> {
  // Quick category filter for the 12 Pro Tools: 'all' | 'motion' | 'enhance' | 'audio' | 'workflow'
  String _cat = 'all';

  // #1 Speed Ramp
  String _rampPreset = 'hero';
  bool _rampKeepAudio = true;
  bool _rampReplace = true;

  // #2 Optical Flow / 60fps Slow-Mo
  double _slowMoSpeed = 0.5;
  int _slowMoFps = 60;
  bool _slowMoOpticalFlow = true;

  // #3 AI Upscaler & Denoiser
  int _upscaleHeight = 1080;
  String _denoiseLevel = 'medium';
  double _upscaleSharpen = 0.65;

  // #4 Split-Screen & PIP
  String _layoutId = 'side_by_side';
  String _layoutRatio = '16:9';
  double _pipScale = 0.28;
  String _pipCorner = 'bottom_right';
  bool _layoutMixAudio = false;
  final List<String> _extraLayoutPaths = [];

  // #5 Motion Tracking / Auto-Follow
  double _trackStartX = 0.50;
  double _trackStartY = 0.42;
  double _trackBoxSize = 0.16;
  List<({double timeSec, double x, double y})> _lastTrackPoints = const [];

  // #6 Smart Face / Plate / Logo Blur & Mosaic
  String _censorMode = 'blur'; // 'blur' | 'mosaic' | 'black_bar'
  double _censorX = 0.50;
  double _censorY = 0.36;
  double _censorW = 0.22;
  double _censorH = 0.22;
  double _censorStrength = 0.78;
  bool _censorUseTimeRange = false;
  final TextEditingController _censorStartCtrl = TextEditingController(text: '0');
  final TextEditingController _censorEndCtrl = TextEditingController(text: '5');

  // #7 Pro Audio Mastering Rack (10-Band EQ + -14 LUFS)
  String _masterPreset = 'youtube_podcast';
  final List<double> _customEq = List<double>.filled(10, 0.0);
  bool _masterComp = true;
  bool _masterDeEss = false;
  bool _masterNorm = true;
  double _masterLufs = -14.0;

  // #8 Auto Scene Detection
  double _sceneThreshold = 0.35;
  List<double> _detectedScenes = const [];

  // #10 Reverse / Boomerang / Seamless Loop
  String _loopMode = 'reverse';
  bool _reverseAudio = true;
  int _loopCycles = 2;

  // #11 Proxy Workflow
  int _proxyHeight = 540;

  // #12 Chapters + Batch Multi-Ratio Export
  final TextEditingController _chaptersCtrl = TextEditingController();
  bool _batch16x9 = true;
  bool _batch9x16 = true;
  bool _batch1x1 = false;
  int _batchHeight = 1080;

  @override
  void dispose() {
    _censorStartCtrl.dispose();
    _censorEndCtrl.dispose();
    _chaptersCtrl.dispose();
    super.dispose();
  }

  Future<void> _runProVideoOp(
    String label,
    Future<String> Function(
      String inputPath,
      void Function(double) onProg,
      void Function(String) onMsg,
    ) action, {
    bool replaceClip = true,
  }) async {
    final path = widget.activeVideoPath;
    if (widget.isProcessing || path == null || !File(path).existsSync()) return;
    widget.onStatusUpdate(true, '$label...', 0.04);
    try {
      final out = await action(
        path,
        (pr) => widget.onStatusUpdate(true, '$label (${(pr * 100).round()}%)...', pr),
        (msg) => widget.onStatusUpdate(true, msg, 0.25),
      );
      if (!mounted) return;
      await widget.onVideoOutputReady(out, replaceActiveClip: replaceClip);
      widget.onStatusUpdate(false, '$label Complete: ${p.basename(out)}', 1.0);
    } catch (e) {
      if (!mounted) return;
      widget.onStatusUpdate(
        false,
        ProStudioService.isCancelRequested ? 'Cancelled.' : '$label Error: $e',
        0.0,
      );
    }
  }

  Widget _card({
    required String badge,
    required String title,
    required IconData icon,
    required Color accent,
    required Widget child,
  }) {
    final th = StudioTheme.current;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: th.bgPanel,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: accent.withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: accent.withAlpha(38),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(icon, size: 14, color: accent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.2,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  bool _showCat(String c) => _cat == 'all' || _cat == c;

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final busy = widget.isProcessing;
    final hasVid = widget.hasVideos &&
        widget.activeVideoPath != null &&
        File(widget.activeVideoPath!).existsSync();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top Pro Studio Category Bar
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: th.bgInput,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF06B6D4).withAlpha(85)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in const [
                  (id: 'all', label: 'All (12 Pro)'),
                  (id: 'motion', label: 'Speed / Loop / Track'),
                  (id: 'enhance', label: '4K / Blur / PIP'),
                  (id: 'audio', label: 'Audio Rack'),
                  (id: 'workflow', label: 'Scenes / Thumb / Proxy'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: InkWell(
                      onTap: () => setState(() => _cat = item.id),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7.5, vertical: 4),
                        decoration: BoxDecoration(
                          color: _cat == item.id
                              ? const Color(0xFF06B6D4).withAlpha(48)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: _cat == item.id
                                ? const Color(0xFF22D3EE)
                                : Colors.white12,
                          ),
                        ),
                        child: Text(
                          item.label,
                          style: TextStyle(
                            fontSize: 9.8,
                            fontWeight: _cat == item.id
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: _cat == item.id
                                ? const Color(0xFF67E8F9)
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),

        // =====================================================================
        // #1 SPEED RAMPING (VELOCITY CURVES)
        // =====================================================================
        if (_showCat('motion'))
          _card(
            badge: 'PRO 1',
            title: 'Speed Ramping (Velocity Curves)',
            icon: Icons.speed_rounded,
            accent: const Color(0xFF06B6D4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _rampPreset,
                  isDense: true,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Velocity Curve Preset',
                    isDense: true,
                  ),
                  items: [
                    for (final pr in ProStudioService.speedRampPresets)
                      DropdownMenuItem(
                        value: pr.id,
                        child: Text('${pr.name} — ${pr.desc}',
                            overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _rampPreset = v ?? 'hero'),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Keep Audio',
                        value: _rampKeepAudio,
                        activeColor: const Color(0xFF06B6D4),
                        enabled: !busy,
                        boxed: true,
                        onChanged: (v) => setState(() => _rampKeepAudio = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Replace V1',
                        value: _rampReplace,
                        activeColor: const Color(0xFF22C55E),
                        enabled: !busy,
                        boxed: true,
                        onChanged: (v) => setState(() => _rampReplace = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Speed Ramp',
                            (pth, onP, onM) => ProStudioService.applySpeedRamp(
                              pth,
                              presetId: _rampPreset,
                              keepAudio: _rampKeepAudio,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                            replaceClip: _rampReplace,
                          ),
                  icon: const Icon(Icons.bolt_rounded, size: 14),
                  label: const Text('Apply Velocity Speed Ramp',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #2 SMOOTH 60FPS OPTICAL FLOW / AI SLOW-MO
        // =====================================================================
        if (_showCat('motion'))
          _card(
            badge: 'PRO 2',
            title: '60fps Optical Flow & Ultra Slow-Mo',
            icon: Icons.slow_motion_video_rounded,
            accent: const Color(0xFFA855F7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<double>(
                        value: _slowMoSpeed,
                        isDense: true,
                        isExpanded: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Speed',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 1.0, child: Text('1.0x (60fps Boost)')),
                          DropdownMenuItem(
                              value: 0.5, child: Text('0.5x (2x Slow-Mo)')),
                          DropdownMenuItem(
                              value: 0.25, child: Text('0.25x (4x Cinema)')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _slowMoSpeed = v ?? 0.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 92,
                      child: DropdownButtonFormField<int>(
                        value: _slowMoFps,
                        isDense: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'FPS',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 60, child: Text('60 fps')),
                          DropdownMenuItem(value: 120, child: Text('120 fps')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _slowMoFps = v ?? 60),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                StudioCompactToggle(
                  label: 'Optical Flow Motion Interpolation (Best Quality)',
                  value: _slowMoOpticalFlow,
                  activeColor: const Color(0xFFA855F7),
                  enabled: !busy,
                  boxed: true,
                  onChanged: (v) => setState(() => _slowMoOpticalFlow = v),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Optical Flow Slow-Mo',
                            (pth, onP, onM) =>
                                ProStudioService.applyOpticalFlowSlowMo(
                              pth,
                              speed: _slowMoSpeed,
                              targetFps: _slowMoFps,
                              opticalFlow: _slowMoOpticalFlow,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                          ),
                  icon: const Icon(Icons.auto_awesome_motion_rounded, size: 14),
                  label: const Text('Render Smooth Optical Flow',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #3 VIDEO UPSCALER & LOW-LIGHT DENOISER
        // =====================================================================
        if (_showCat('enhance'))
          _card(
            badge: 'PRO 3',
            title: 'AI Upscaler & Low-Light Denoiser',
            icon: Icons.hd_rounded,
            accent: const Color(0xFF22C55E),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        value: _upscaleHeight,
                        isDense: true,
                        isExpanded: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Target Quality',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 1080, child: Text('1080p Full HD')),
                          DropdownMenuItem(
                              value: 1440, child: Text('2K QHD (1440p)')),
                          DropdownMenuItem(
                              value: 2160, child: Text('4K UHD (2160p)')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _upscaleHeight = v ?? 1080),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _denoiseLevel,
                        isDense: true,
                        isExpanded: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Denoise',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 'off', child: Text('Off')),
                          DropdownMenuItem(value: 'light', child: Text('Light')),
                          DropdownMenuItem(
                              value: 'medium', child: Text('Medium')),
                          DropdownMenuItem(
                              value: 'strong', child: Text('Strong (Night)')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _denoiseLevel = v ?? 'medium'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    const Text('Detail Sharpen:',
                        style: TextStyle(fontSize: 10, color: Colors.white70)),
                    const Spacer(),
                    Text('${(_upscaleSharpen * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: Color(0xFF4ADE80))),
                  ],
                ),
                Slider(
                  value: _upscaleSharpen,
                  min: 0.0,
                  max: 1.5,
                  activeColor: const Color(0xFF22C55E),
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _upscaleSharpen = v),
                ),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Upscale & Denoise',
                            (pth, onP, onM) =>
                                ProStudioService.upscaleAndDenoise(
                              pth,
                              targetHeight: _upscaleHeight,
                              denoiseLevel: _denoiseLevel,
                              sharpenStrength: _upscaleSharpen,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                          ),
                  icon: const Icon(Icons.auto_fix_high_rounded, size: 14),
                  label: Text('Enhance to ${_upscaleHeight}p',
                      style: const TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #4 PRO SPLIT-SCREEN & FACECAM PIP LAYOUTS
        // =====================================================================
        if (_showCat('enhance'))
          _card(
            badge: 'PRO 4',
            title: 'Split-Screen & Facecam PIP Studio',
            icon: Icons.view_quilt_rounded,
            accent: const Color(0xFF38BDF8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _layoutId,
                        isDense: true,
                        isExpanded: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Layout',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(
                              value: 'side_by_side',
                              child: Text('Side-by-Side (2)')),
                          DropdownMenuItem(
                              value: 'top_bottom',
                              child: Text('Top / Bottom (2)')),
                          DropdownMenuItem(
                              value: 'pip_cam', child: Text('Facecam PIP (2)')),
                          DropdownMenuItem(
                              value: 'grid_3', child: Text('3-Clip Pro Grid')),
                          DropdownMenuItem(
                              value: 'grid_4', child: Text('2×2 Quad Grid (4)')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) =>
                                setState(() => _layoutId = v ?? 'side_by_side'),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SizedBox(
                      width: 82,
                      child: DropdownButtonFormField<String>(
                        value: _layoutRatio,
                        isDense: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Ratio',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: '16:9', child: Text('16:9')),
                          DropdownMenuItem(value: '9:16', child: Text('9:16')),
                          DropdownMenuItem(value: '1:1', child: Text('1:1')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _layoutRatio = v ?? '16:9'),
                      ),
                    ),
                  ],
                ),
                if (_layoutId == 'pip_cam') ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: _pipCorner,
                          isDense: true,
                          style: const TextStyle(
                              fontSize: 10.5, color: Colors.white),
                          decoration: const InputDecoration(
                            labelText: 'PIP Corner',
                            isDense: true,
                          ),
                          items: const [
                            DropdownMenuItem(
                                value: 'bottom_right',
                                child: Text('Bottom Right')),
                            DropdownMenuItem(
                                value: 'bottom_left',
                                child: Text('Bottom Left')),
                            DropdownMenuItem(
                                value: 'top_right', child: Text('Top Right')),
                            DropdownMenuItem(
                                value: 'top_left', child: Text('Top Left')),
                          ],
                          onChanged: busy
                              ? null
                              : (v) => setState(
                                  () => _pipCorner = v ?? 'bottom_right'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('PIP Size: ${(_pipScale * 100).round()}%',
                                style: const TextStyle(
                                    fontSize: 9.5, color: Colors.white70)),
                            Slider(
                              value: _pipScale,
                              min: 0.16,
                              max: 0.48,
                              activeColor: const Color(0xFF38BDF8),
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => _pipScale = v),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final res = await FilePicker.platform.pickFiles(
                                  type: FileType.video,
                                  allowMultiple: true,
                                );
                                if (res != null && mounted) {
                                  setState(() {
                                    _extraLayoutPaths
                                      ..clear()
                                      ..addAll(res.paths.whereType<String>());
                                  });
                                }
                              },
                        icon: const Icon(Icons.video_call_rounded, size: 14),
                        label: Text(
                          _extraLayoutPaths.isEmpty
                              ? 'Pick Videos (${widget.clips.length} on V1)'
                              : '${_extraLayoutPaths.length} Picked',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Mix All Audio',
                        value: _layoutMixAudio,
                        activeColor: const Color(0xFF38BDF8),
                        enabled: !busy,
                        boxed: true,
                        onChanged: (v) => setState(() => _layoutMixAudio = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final List<String> sources = _extraLayoutPaths.length >= 2
                              ? List<String>.from(_extraLayoutPaths)
                              : <String>[
                                  if (widget.activeVideoPath != null)
                                    widget.activeVideoPath!,
                                  ..._extraLayoutPaths,
                                  for (final c in widget.clips)
                                    if (c.path != widget.activeVideoPath) c.path,
                                ];
                          if (sources.length < 2) {
                            widget.onStatusUpdate(
                              false,
                              'Pick at least 2 videos (or have 2+ clips on V1) for Split-Screen/PIP!',
                              0.0,
                            );
                            return;
                          }
                          widget.onStatusUpdate(
                              true, 'Building Pro Split-Screen / PIP...', 0.05);
                          try {
                            final out =
                                await ProStudioService.buildSplitScreenOrPip(
                              inputPaths: sources,
                              layoutId: _layoutId,
                              aspectRatio: _layoutRatio,
                              pipScale: _pipScale,
                              pipCorner: _pipCorner,
                              mixAllAudio: _layoutMixAudio,
                              onProgress: (pVal) => widget.onStatusUpdate(
                                  true,
                                  'Rendering Layout ${(pVal * 100).round()}%...',
                                  pVal),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.25),
                            );
                            if (!mounted) return;
                            await widget.onVideoOutputReady(out,
                                replaceActiveClip: false);
                            widget.onStatusUpdate(
                                false, 'Layout Ready: ${p.basename(out)}', 1.0);
                          } catch (e) {
                            if (mounted) {
                              widget.onStatusUpdate(
                                  false, 'Layout Error: $e', 0.0);
                            }
                          }
                        },
                  icon: const Icon(Icons.grid_view_rounded, size: 14),
                  label: const Text('Create Split-Screen / PIP',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #5 MOTION TRACKING / AUTO-FOLLOW
        // =====================================================================
        if (_showCat('motion'))
          _card(
            badge: 'PRO 5',
            title: 'Motion Tracking (Attach Text / Sticker)',
            icon: Icons.my_location_rounded,
            accent: const Color(0xFFF59E0B),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.selectedLayer != null
                      ? 'Target Layer: "${widget.selectedLayer!.name}" (will follow motion!)'
                      : 'Select any Text / Sticker / Image layer on V2 to auto-follow!',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: widget.selectedLayer != null
                        ? const Color(0xFFFDE047)
                        : Colors.white60,
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Start X: ${(_trackStartX * 100).round()}%',
                              style: const TextStyle(
                                  fontSize: 9.5, color: Colors.white70)),
                          Slider(
                            value: _trackStartX,
                            min: 0.1,
                            max: 0.9,
                            activeColor: const Color(0xFFF59E0B),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => _trackStartX = v),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Start Y: ${(_trackStartY * 100).round()}%',
                              style: const TextStyle(
                                  fontSize: 9.5, color: Colors.white70)),
                          Slider(
                            value: _trackStartY,
                            min: 0.1,
                            max: 0.9,
                            activeColor: const Color(0xFFF59E0B),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => _trackStartY = v),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy || !hasVid)
                            ? null
                            : () async {
                                widget.onStatusUpdate(
                                    true, 'Tracking object motion...', 0.08);
                                try {
                                  final pts = await ProStudioService
                                      .analyzeMotionTrackPath(
                                    widget.activeVideoPath!,
                                    startX: _trackStartX,
                                    startY: _trackStartY,
                                    boxSize: _trackBoxSize,
                                    onProgress: (pVal) => widget.onStatusUpdate(
                                      true,
                                      'Motion Tracking ${(pVal * 100).round()}%...',
                                      pVal,
                                    ),
                                    onStatus: (m) =>
                                        widget.onStatusUpdate(true, m, 0.25),
                                  );
                                  if (!mounted) return;
                                  setState(() => _lastTrackPoints = pts);
                                  if (widget.selectedLayer != null) {
                                    widget.onApplyMotionTrackToSelectedLayer(pts);
                                    widget.onStatusUpdate(
                                      false,
                                      'Tracked ${pts.length} motion keyframes onto "${widget.selectedLayer!.name}"!',
                                      1.0,
                                    );
                                  } else {
                                    widget.onStatusUpdate(
                                      false,
                                      'Tracked ${pts.length} points! Select a V2 layer and click Attach.',
                                      1.0,
                                    );
                                  }
                                } catch (e) {
                                  if (mounted) {
                                    widget.onStatusUpdate(
                                        false, 'Track Error: $e', 0.0);
                                  }
                                }
                              },
                        icon: const Icon(Icons.track_changes_rounded, size: 14),
                        label: const Text('Track & Attach',
                            style: TextStyle(fontSize: 10.5)),
                      ),
                    ),
                    if (_lastTrackPoints.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      OutlinedButton(
                        onPressed: (busy || widget.selectedLayer == null)
                            ? null
                            : () => widget.onApplyMotionTrackToSelectedLayer(
                                _lastTrackPoints),
                        child: Text('Attach (${_lastTrackPoints.length})',
                            style: const TextStyle(fontSize: 10)),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

        // =====================================================================
        // #6 SMART FACE / LICENSE PLATE / LOGO BLUR & MOSAIC (CENSOR)
        // =====================================================================
        if (_showCat('enhance'))
          _card(
            badge: 'PRO 6',
            title: 'Face / Plate / Logo Blur & Mosaic',
            icon: Icons.blur_on_rounded,
            accent: const Color(0xFFEC4899),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _censorMode,
                  isDense: true,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Censor Style',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'blur', child: Text('Smooth Gaussian Blur')),
                    DropdownMenuItem(
                        value: 'mosaic', child: Text('Pixel Mosaic (News)')),
                    DropdownMenuItem(
                        value: 'black_bar', child: Text('Solid Black Censor Box')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _censorMode = v ?? 'blur'),
                ),
                const SizedBox(height: 6),
                // Mini live visual region preview
                Container(
                  height: 66,
                  decoration: BoxDecoration(
                    color: const Color(0xFF070B16),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: LayoutBuilder(
                    builder: (_, box) {
                      final double rw =
                          (box.maxWidth * _censorW).clamp(12.0, box.maxWidth).toDouble();
                      final double rh =
                          (box.maxHeight * _censorH).clamp(10.0, box.maxHeight).toDouble();
                      final double left = (box.maxWidth * _censorX - rw * 0.5)
                          .clamp(0.0, (box.maxWidth - rw).clamp(0.0, box.maxWidth))
                          .toDouble();
                      final double top = (box.maxHeight * _censorY - rh * 0.5)
                          .clamp(0.0, (box.maxHeight - rh).clamp(0.0, box.maxHeight))
                          .toDouble();
                      return Stack(
                        children: [
                          Positioned(
                            left: left,
                            top: top,
                            width: rw,
                            height: rh,
                            child: Container(
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _censorMode == 'black_bar'
                                    ? Colors.black
                                    : const Color(0xFFEC4899).withAlpha(90),
                                border: Border.all(
                                  color: const Color(0xFFF472B6),
                                  width: 1.4,
                                ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: Text(
                                _censorMode.toUpperCase(),
                                style: const TextStyle(
                                    fontSize: 8,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: _censorX,
                        min: 0.05,
                        max: 0.95,
                        activeColor: const Color(0xFFEC4899),
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _censorX = v),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: _censorY,
                        min: 0.05,
                        max: 0.95,
                        activeColor: const Color(0xFFEC4899),
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _censorY = v),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                          'X: ${(_censorX * 100).round()}%  •  Y: ${(_censorY * 100).round()}%',
                          style: const TextStyle(
                              fontSize: 9.5, color: Colors.white60)),
                    ),
                    Text(
                        'Size: ${(_censorW * 100).round()}×${(_censorH * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 9.5, color: Colors.white60)),
                  ],
                ),
                Row(
                  children: [
                    Expanded(
                      child: Slider(
                        value: _censorW,
                        min: 0.06,
                        max: 0.75,
                        activeColor: const Color(0xFFA855F7),
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _censorW = v),
                      ),
                    ),
                    Expanded(
                      child: Slider(
                        value: _censorH,
                        min: 0.06,
                        max: 0.75,
                        activeColor: const Color(0xFFA855F7),
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _censorH = v),
                      ),
                    ),
                  ],
                ),
                StudioCompactToggle(
                  label: 'Limit to Time Range (Start -> End sec)',
                  value: _censorUseTimeRange,
                  activeColor: const Color(0xFFEC4899),
                  enabled: !busy,
                  boxed: true,
                  onChanged: (v) => setState(() => _censorUseTimeRange = v),
                ),
                if (_censorUseTimeRange) ...[
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _censorStartCtrl,
                          style: const TextStyle(fontSize: 11),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'Start (sec)', isDense: true),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TextField(
                          controller: _censorEndCtrl,
                          style: const TextStyle(fontSize: 11),
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                              labelText: 'End (sec)', isDense: true),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Smart Censor',
                            (pth, onP, onM) =>
                                ProStudioService.applyCensorRegion(
                              pth,
                              mode: _censorMode,
                              xNorm: _censorX,
                              yNorm: _censorY,
                              wNorm: _censorW,
                              hNorm: _censorH,
                              strength: _censorStrength,
                              startSec: _censorUseTimeRange
                                  ? double.tryParse(_censorStartCtrl.text)
                                  : null,
                              endSec: _censorUseTimeRange
                                  ? double.tryParse(_censorEndCtrl.text)
                                  : null,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                          ),
                  icon: const Icon(Icons.privacy_tip_rounded, size: 14),
                  label: const Text('Apply Blur / Mosaic Censor',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #7 PRO AUDIO MASTERING RACK (10-BAND EQ + COMPRESSOR + -14 LUFS)
        // =====================================================================
        if (_showCat('audio'))
          _card(
            badge: 'PRO 7',
            title: 'Audio Mastering Rack (10-Band EQ • LUFS)',
            icon: Icons.equalizer_rounded,
            accent: const Color(0xFF10B981),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _masterPreset,
                  isDense: true,
                  isExpanded: true,
                  style: const TextStyle(fontSize: 10.8, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Studio Mastering Preset',
                    isDense: true,
                  ),
                  items: [
                    for (final pr in ProStudioService.audioMasterPresets)
                      DropdownMenuItem(
                        value: pr.id,
                        child: Text(pr.name, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) {
                          if (v == null) return;
                          final pr = ProStudioService.audioMasterPresets
                              .firstWhere(
                                (e) => e.id == v,
                                orElse: () =>
                                    ProStudioService.audioMasterPresets.first,
                              );
                          setState(() {
                            _masterPreset = v;
                            if (v != 'custom_eq') {
                              for (int i = 0; i < 10; i++) {
                                _customEq[i] = pr.eqDb[i];
                              }
                            }
                          });
                        },
                ),
                const SizedBox(height: 6),
                // Interactive 10-Band Graphic Equalizer!
                Container(
                  height: 112,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF070C17),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: [
                      for (int i = 0; i < 10; i++)
                        Expanded(
                          child: Column(
                            children: [
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      trackHeight: 2.0,
                                      thumbShape: const RoundSliderThumbShape(
                                          enabledThumbRadius: 4),
                                      overlayShape:
                                          const RoundSliderOverlayShape(
                                              overlayRadius: 7),
                                    ),
                                    child: Slider(
                                      value: _customEq[i].clamp(-12.0, 12.0),
                                      min: -12.0,
                                      max: 12.0,
                                      activeColor: const Color(0xFF10B981),
                                      inactiveColor: Colors.white12,
                                      onChanged: busy
                                          ? null
                                          : (v) => setState(() {
                                                _customEq[i] = v;
                                                _masterPreset = 'custom_eq';
                                              }),
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                ProStudioService.eqBandFreqs[i] >= 1000
                                    ? '${ProStudioService.eqBandFreqs[i] ~/ 1000}k'
                                    : '${ProStudioService.eqBandFreqs[i]}',
                                style: const TextStyle(
                                    fontSize: 7.5, color: Colors.white54),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Compressor',
                        value: _masterComp,
                        activeColor: const Color(0xFF10B981),
                        enabled: !busy,
                        boxed: true,
                        onChanged: (v) => setState(() => _masterComp = v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'De-Esser',
                        value: _masterDeEss,
                        activeColor: const Color(0xFF10B981),
                        enabled: !busy,
                        boxed: true,
                        onChanged: (v) => setState(() => _masterDeEss = v),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                StudioCompactToggle(
                  label: 'YouTube / TikTok Loudness (${_masterLufs.round()} LUFS)',
                  value: _masterNorm,
                  activeColor: const Color(0xFF06B6D4),
                  enabled: !busy,
                  boxed: true,
                  onChanged: (v) => setState(() => _masterNorm = v),
                ),
                if (_masterNorm)
                  Slider(
                    value: _masterLufs,
                    min: -20.0,
                    max: -10.0,
                    divisions: 10,
                    activeColor: const Color(0xFF06B6D4),
                    onChanged:
                        busy ? null : (v) => setState(() => _masterLufs = v),
                  ),
                const SizedBox(height: 4),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Pro Audio Master',
                            (pth, onP, onM) =>
                                ProStudioService.masterVideoAudio(
                              pth,
                              presetId: _masterPreset,
                              customEqBandsDb: List<double>.from(_customEq),
                              enableCompressor: _masterComp,
                              enableDeEsser: _masterDeEss,
                              normalizeLoudness: _masterNorm,
                              targetLufs: _masterLufs,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                          ),
                  icon: const Icon(Icons.graphic_eq_rounded, size: 14),
                  label: const Text('Master Audio (Lossless Video)',
                      style: TextStyle(fontSize: 11)),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #8 AUTO SCENE DETECTION & SMART CUT SPLITTER
        // =====================================================================
        if (_showCat('workflow'))
          _card(
            badge: 'PRO 8',
            title: 'Auto Scene Detection & Smart Cut',
            icon: Icons.content_cut_rounded,
            accent: const Color(0xFF22D3EE),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Text('Cut Sensitivity:',
                        style: TextStyle(fontSize: 10, color: Colors.white70)),
                    const Spacer(),
                    Text('${((1.0 - _sceneThreshold) * 100).round()}%',
                        style: const TextStyle(
                            fontSize: 10,
                            fontFamily: 'Consolas',
                            color: Color(0xFF22D3EE))),
                  ],
                ),
                Slider(
                  value: _sceneThreshold,
                  min: 0.15,
                  max: 0.65,
                  activeColor: const Color(0xFF22D3EE),
                  onChanged:
                      busy ? null : (v) => setState(() => _sceneThreshold = v),
                ),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () async {
                          widget.onStatusUpdate(
                              true, 'Scanning video for scene changes...', 0.08);
                          try {
                            final cuts = await ProStudioService.detectScenes(
                              widget.activeVideoPath!,
                              threshold: _sceneThreshold,
                              onProgress: (pVal) => widget.onStatusUpdate(
                                  true,
                                  'Detecting Scenes ${(pVal * 100).round()}%...',
                                  pVal),
                              onStatus: (m) =>
                                  widget.onStatusUpdate(true, m, 0.2),
                            );
                            if (!mounted) return;
                            setState(() => _detectedScenes = cuts);
                            widget.onStatusUpdate(
                              false,
                              cuts.isEmpty
                                  ? 'No strong scene cuts detected (try lowering threshold).'
                                  : 'Found ${cuts.length} scene changes! Click Markers or Auto-Split.',
                              1.0,
                            );
                          } catch (e) {
                            if (mounted) {
                              widget.onStatusUpdate(
                                  false, 'Scene Detect Error: $e', 0.0);
                            }
                          }
                        },
                  icon: const Icon(Icons.radar_rounded, size: 14),
                  label: const Text('Scan Scene Cuts',
                      style: TextStyle(fontSize: 11)),
                ),
                if (_detectedScenes.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Found ${_detectedScenes.length} cuts: ${_detectedScenes.take(6).map((s) => "${s.toStringAsFixed(1)}s").join(", ")}${_detectedScenes.length > 6 ? "..." : ""}',
                    style:
                        const TextStyle(fontSize: 9.8, color: Color(0xFF67E8F9)),
                  ),
                  const SizedBox(height: 5),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => widget.onApplyDetectedScenes(
                                    _detectedScenes,
                                    splitClips: false,
                                  ),
                          child: const Text('Add Markers',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: ElevatedButton(
                          onPressed: busy
                              ? null
                              : () => widget.onApplyDetectedScenes(
                                    _detectedScenes,
                                    splitClips: true,
                                  ),
                          child: const Text('Auto-Split V1',
                              style: TextStyle(fontSize: 10)),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

        // =====================================================================
        // #9 YOUTUBE THUMBNAIL & COVER FRAME DESIGNER
        // =====================================================================
        if (_showCat('workflow'))
          _card(
            badge: 'PRO 9',
            title: 'YouTube Thumbnail & Cover Designer',
            icon: Icons.photo_size_select_large_rounded,
            accent: const Color(0xFFFACC15),
            child: Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (busy || !hasVid)
                        ? null
                        : () => _launchThumbnailDesigner(autoBest: false),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFFACC15),
                      foregroundColor: Colors.black,
                    ),
                    icon: const Icon(Icons.camera_alt_rounded, size: 14),
                    label: const Text('Current Frame',
                        style: TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (busy || !hasVid)
                        ? null
                        : () => _launchThumbnailDesigner(autoBest: true),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 14),
                    label: const Text('Auto Best Frame',
                        style: TextStyle(fontSize: 10.5)),
                  ),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #10 REVERSE VIDEO, BOOMERANG & SEAMLESS LOOP MAKER
        // =====================================================================
        if (_showCat('motion'))
          _card(
            badge: 'PRO 10',
            title: 'Reverse, Boomerang & Seamless Loop',
            icon: Icons.loop_rounded,
            accent: const Color(0xFFF97316),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  value: _loopMode,
                  isDense: true,
                  style: const TextStyle(fontSize: 11, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Mode',
                    isDense: true,
                  ),
                  items: const [
                    DropdownMenuItem(
                        value: 'reverse', child: Text('Reverse Video (Backwards)')),
                    DropdownMenuItem(
                        value: 'boomerang',
                        child: Text('Boomerang (Forward + Reverse)')),
                    DropdownMenuItem(
                        value: 'seamless_loop',
                        child: Text('Seamless Crossfade Loop')),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() => _loopMode = v ?? 'reverse'),
                ),
                const SizedBox(height: 6),
                if (_loopMode == 'reverse')
                  StudioCompactToggle(
                    label: 'Reverse Audio Too',
                    value: _reverseAudio,
                    activeColor: const Color(0xFFF97316),
                    enabled: !busy,
                    boxed: true,
                    onChanged: (v) => setState(() => _reverseAudio = v),
                  )
                else ...[
                  Row(
                    children: [
                      const Text('Loop Cycles:',
                          style: TextStyle(fontSize: 10, color: Colors.white70)),
                      const Spacer(),
                      Text('${_loopCycles}x',
                          style: const TextStyle(
                              fontSize: 10,
                              fontFamily: 'Consolas',
                              color: Color(0xFFFB923C))),
                    ],
                  ),
                  Slider(
                    value: _loopCycles.toDouble(),
                    min: _loopMode == 'seamless_loop' ? 2.0 : 1.0,
                    max: 6.0,
                    divisions: _loopMode == 'seamless_loop' ? 4 : 5,
                    activeColor: const Color(0xFFF97316),
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _loopCycles = v.round()),
                  ),
                ],
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  onPressed: (busy || !hasVid)
                      ? null
                      : () => _runProVideoOp(
                            'Reverse / Loop',
                            (pth, onP, onM) =>
                                ProStudioService.createReverseOrLoop(
                              pth,
                              mode: _loopMode,
                              includeAudio: _reverseAudio,
                              loopCount: _loopCycles,
                              onProgress: onP,
                              onStatus: onM,
                            ),
                          ),
                  icon: const Icon(Icons.replay_rounded, size: 14),
                  label: Text(
                    _loopMode == 'reverse'
                        ? 'Reverse Clip'
                        : (_loopMode == 'boomerang'
                            ? 'Create Boomerang'
                            : 'Create Seamless Loop'),
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ],
            ),
          ),

        // =====================================================================
        // #11 PRO PROXY MEDIA WORKFLOW (ZERO-LAG 4K EDITING)
        // =====================================================================
        if (_showCat('workflow'))
          _card(
            badge: 'PRO 11',
            title: 'Proxy Media Workflow (Zero-Lag 4K)',
            icon: Icons.rocket_launch_rounded,
            accent: const Color(0xFF6366F1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: widget.proxyModeEnabled
                        ? const Color(0xFF6366F1).withAlpha(38)
                        : Colors.white.withAlpha(10),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: widget.proxyModeEnabled
                          ? const Color(0xFF818CF8)
                          : Colors.white12,
                    ),
                  ),
                  child: Text(
                    widget.proxyModeEnabled
                        ? 'PROXY ON (${widget.proxiedClipsCount}/${widget.clips.length} clips) • Export uses ORIGINAL 4K!'
                        : 'Edit heavy 4K clips lag-free; final export always uses full original quality.',
                    style: const TextStyle(fontSize: 9.8, color: Colors.white70),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    SizedBox(
                      width: 94,
                      child: DropdownButtonFormField<int>(
                        value: _proxyHeight,
                        isDense: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Proxy',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 480, child: Text('480p')),
                          DropdownMenuItem(value: 540, child: Text('540p')),
                          DropdownMenuItem(value: 720, child: Text('720p')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _proxyHeight = v ?? 540),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy || widget.clips.isEmpty)
                            ? null
                            : () => widget.onGenerateProxies(
                                proxyHeight: _proxyHeight),
                        icon: const Icon(Icons.bolt_rounded, size: 14),
                        label: const Text('Build Proxies',
                            style: TextStyle(fontSize: 10.5)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: StudioCompactToggle(
                        label: 'Use Proxies',
                        value: widget.proxyModeEnabled,
                        activeColor: const Color(0xFF818CF8),
                        enabled: !busy && widget.proxiedClipsCount > 0,
                        boxed: true,
                        onChanged: (v) => widget.onToggleProxyMode(v),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: busy ? null : widget.onClearProxyCache,
                      child: const Text('Clear Cache',
                          style: TextStyle(fontSize: 10)),
                    ),
                  ],
                ),
              ],
            ),
          ),

        // =====================================================================
        // #12 SMART AUTO-CHAPTERS + BATCH MULTI-RATIO EXPORT
        // =====================================================================
        if (_showCat('workflow'))
          _card(
            badge: 'PRO 12',
            title: 'Auto-Chapters & Multi-Ratio Batch Export',
            icon: Icons.playlist_add_check_rounded,
            accent: const Color(0xFF14B8A6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          final txt = ProStudioService
                              .generateYoutubeChaptersAndDescription(
                            markers: widget.markers,
                            captions: widget.captions,
                            clips: widget.clips,
                            projectTitle: widget.activeVideoName,
                          );
                          setState(() => _chaptersCtrl.text = txt);
                        },
                        icon: const Icon(Icons.list_alt_rounded, size: 14),
                        label: const Text('Generate YT Chapters',
                            style: TextStyle(fontSize: 10.2)),
                      ),
                    ),
                    if (_chaptersCtrl.text.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Copy Chapters & Description',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          Clipboard.setData(
                              ClipboardData(text: _chaptersCtrl.text));
                          widget.onStatusUpdate(
                              false, 'Copied YouTube Chapters to Clipboard!', 1.0);
                        },
                        icon: const Icon(Icons.copy_rounded,
                            size: 15, color: Color(0xFF2DD4BF)),
                      ),
                    ],
                  ],
                ),
                if (_chaptersCtrl.text.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  TextField(
                    controller: _chaptersCtrl,
                    maxLines: 5,
                    style: const TextStyle(
                        fontSize: 10, fontFamily: 'Consolas', color: Colors.white),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const Divider(height: 14, color: Colors.white12),
                const Text(
                  '1-Click Multi-Ratio Export (16:9 + 9:16 + 1:1):',
                  style: TextStyle(
                      fontSize: 10.2,
                      fontWeight: FontWeight.bold,
                      color: Colors.white70),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    FilterChip(
                      label: const Text('16:9 YT', style: TextStyle(fontSize: 10)),
                      selected: _batch16x9,
                      onSelected: busy
                          ? null
                          : (v) => setState(() => _batch16x9 = v),
                    ),
                    FilterChip(
                      label:
                          const Text('9:16 Reels', style: TextStyle(fontSize: 10)),
                      selected: _batch9x16,
                      onSelected: busy
                          ? null
                          : (v) => setState(() => _batch9x16 = v),
                    ),
                    FilterChip(
                      label:
                          const Text('1:1 Square', style: TextStyle(fontSize: 10)),
                      selected: _batch1x1,
                      onSelected:
                          busy ? null : (v) => setState(() => _batch1x1 = v),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Row(
                  children: [
                    SizedBox(
                      width: 96,
                      child: DropdownButtonFormField<int>(
                        value: _batchHeight,
                        isDense: true,
                        style:
                            const TextStyle(fontSize: 10.5, color: Colors.white),
                        decoration: const InputDecoration(
                          labelText: 'Quality',
                          isDense: true,
                        ),
                        items: const [
                          DropdownMenuItem(value: 720, child: Text('720p')),
                          DropdownMenuItem(value: 1080, child: Text('1080p')),
                          DropdownMenuItem(value: 2160, child: Text('4K')),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _batchHeight = v ?? 1080),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: (busy ||
                                !widget.hasVideos ||
                                (!_batch16x9 && !_batch9x16 && !_batch1x1))
                            ? null
                            : () {
                                final ratios = <String>[
                                  if (_batch16x9) '16:9',
                                  if (_batch9x16) '9:16',
                                  if (_batch1x1) '1:1',
                                ];
                                widget.onBatchMultiRatioExport(
                                  ratios: ratios,
                                  targetHeight: _batchHeight,
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(Icons.layers_rounded, size: 14),
                        label: const Text('Export All Ratios',
                            style: TextStyle(fontSize: 10.5)),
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

  Future<void> _launchThumbnailDesigner({required bool autoBest}) async {
    final path = widget.activeVideoPath;
    if (path == null || !File(path).existsSync()) return;
    widget.onStatusUpdate(
      true,
      autoBest
          ? 'Extracting sharpest thumbnail frame...'
          : 'Capturing current playhead frame...',
      0.35,
    );
    try {
      final basePng = await ProStudioService.extractThumbnailBaseFrame(
        path,
        atSec: widget.currentSec,
        autoBestFrame: autoBest,
      );
      widget.onStatusUpdate(false, 'Thumbnail Designer Ready.', 1.0);
      if (!mounted) return;
      final savedPath = await showDialog<String>(
        context: context,
        builder: (_) => ProThumbnailDialog(
          baseFramePath: basePng,
          defaultTitle: p.basenameWithoutExtension(widget.activeVideoName),
          initialRatio: widget.aspectRatioMode == '9:16' ? '9:16' : '16:9',
        ),
      );
      if (savedPath != null && mounted) {
        widget.onThumbnailSaved(savedPath);
      }
    } catch (e) {
      if (mounted) {
        widget.onStatusUpdate(false, 'Thumbnail Error: $e', 0.0);
      }
    }
  }
}
