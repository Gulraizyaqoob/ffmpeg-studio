import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/ffmpeg_service.dart';

class TimelinePanel extends StatelessWidget {
  final List<String> videoPaths;
  final List<TimelineLayer> layers;
  final String? selectedLayerId;
  final String? previewPath;
  final Duration currentPos;
  final Duration totalDur;
  final double totalSec;
  final bool isPlaying;
  final bool isProcessing;
  final double pixelsPerSecond;
  final String selectedTransition;

  final VoidCallback onPlayPause;
  final VoidCallback onBladeSplit;
  final void Function(String type) onAddLayer;
  final VoidCallback onExportTimeline;
  final void Function(double val) onZoomChanged;
  final void Function(double sec) onSeek;
  final void Function(TimelineLayer layer) onSelectLayer;
  final void Function(int idx) onToggleVisibility;
  final void Function(int idx) onDeleteLayer;
  final VoidCallback onLayerChanged;
  final void Function(String path) onSelectVideo;
  final void Function(int idx) onRemoveVideo;

  const TimelinePanel({
    super.key,
    required this.videoPaths,
    required this.layers,
    required this.selectedLayerId,
    required this.previewPath,
    required this.currentPos,
    required this.totalDur,
    required this.totalSec,
    required this.isPlaying,
    required this.isProcessing,
    required this.pixelsPerSecond,
    required this.selectedTransition,
    required this.onPlayPause,
    required this.onBladeSplit,
    required this.onAddLayer,
    required this.onExportTimeline,
    required this.onZoomChanged,
    required this.onSeek,
    required this.onSelectLayer,
    required this.onToggleVisibility,
    required this.onDeleteLayer,
    required this.onLayerChanged,
    required this.onSelectVideo,
    required this.onRemoveVideo,
  });

  String _formatDuration(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    final mins = two(d.inMinutes.remainder(60));
    final secs = two(d.inSeconds.remainder(60));
    return d.inHours > 0 ? '${two(d.inHours)}:$mins:$secs' : '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    const double trackHeaderWidth = 175.0;
    const double trackHeight = 46.0;
    final hasVideos = videoPaths.isNotEmpty;
    final currentSec = currentPos.inMilliseconds / 1000.0;
    final timelineWidth = (totalSec * pixelsPerSecond).clamp(900.0, 20000.0);
    final playheadX = (currentSec * pixelsPerSecond).clamp(0.0, timelineWidth);
    final reversedLayers = layers.asMap().entries.toList().reversed.toList();

    return Container(
      margin: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF151E32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(18)),
      ),
      child: Column(
        children: [
          // Top Toolbar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: Colors.white.withAlpha(18))),
            ),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Play / Pause',
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: const Color(0xFF06B6D4),
                    size: 20,
                  ),
                  onPressed: hasVideos ? onPlayPause : null,
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: (isProcessing || previewPath == null) ? null : onBladeSplit,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF06B6D4), Color(0xFFA855F7)],
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.content_cut_rounded, size: 14, color: Colors.white),
                        SizedBox(width: 6),
                        Text('Blade / Split',
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  enabled: !isProcessing,
                  onSelected: onAddLayer,
                  color: const Color(0xFF151E32),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                        value: 'text',
                        child: Row(children: [
                          Icon(Icons.title_rounded, size: 16, color: Color(0xFFA855F7)),
                          SizedBox(width: 8),
                          Text('Add Text Layer'),
                        ])),
                    PopupMenuItem(
                        value: 'image',
                        child: Row(children: [
                          Icon(Icons.image_rounded, size: 16, color: Color(0xFF06B6D4)),
                          SizedBox(width: 8),
                          Text('Add Image / Logo Layer'),
                        ])),
                    PopupMenuItem(
                        value: 'audio',
                        child: Row(children: [
                          Icon(Icons.audiotrack_rounded, size: 16, color: Colors.greenAccent),
                          SizedBox(width: 8),
                          Text('Add Audio Layer'),
                        ])),
                  ],
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF151E32),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFF06B6D4).withAlpha(110)),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.layers_rounded, size: 14, color: Color(0xFF06B6D4)),
                        SizedBox(width: 5),
                        Text('+ Add Layer', style: TextStyle(fontSize: 12, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                const Text('Multi-Layer Timeline (Drag clips to move • Drag overlays on video)',
                    style: TextStyle(fontSize: 11.5, color: Colors.white54)),
                const Spacer(),
                const Icon(Icons.zoom_out_rounded, size: 16, color: Colors.white54),
                SizedBox(
                  width: 90,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                    ),
                    child: Slider(
                      value: pixelsPerSecond,
                      min: 10.0,
                      max: 80.0,
                      activeColor: const Color(0xFF06B6D4),
                      inactiveColor: Colors.white12,
                      onChanged: onZoomChanged,
                    ),
                  ),
                ),
                const Icon(Icons.zoom_in_rounded, size: 16, color: Colors.white54),
                const SizedBox(width: 12),
                if (layers.isNotEmpty)
                  ElevatedButton.icon(
                    onPressed: (isProcessing || !hasVideos) ? null : onExportTimeline,
                    icon: const Icon(Icons.movie_creation_rounded, size: 14),
                    label: Text('Export (${layers.length + 1} Layers)'),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
              ],
            ),
          ),

          // Scrollable Tracks + Time Ruler + Cyan Playhead
          Expanded(
            child: SingleChildScrollView(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: trackHeaderWidth,
                    child: Column(
                      children: [
                        Container(
                          height: 28,
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0B1120),
                            border: Border(
                              right: BorderSide(color: Colors.white.withAlpha(18)),
                              bottom: BorderSide(color: Colors.white.withAlpha(18)),
                            ),
                          ),
                          child: Text(
                            _formatDuration(currentPos),
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              fontFamily: 'Consolas',
                              color: Color(0xFF06B6D4),
                            ),
                          ),
                        ),
                        ...reversedLayers.map((entry) {
                          final idx = entry.key;
                          final layer = entry.value;
                          final isSelected = layer.id == selectedLayerId;
                          final color = layer.type == 'text'
                              ? const Color(0xFFA855F7)
                              : layer.type == 'image'
                                  ? const Color(0xFF06B6D4)
                                  : Colors.greenAccent;
                          return InkWell(
                            onTap: () => onSelectLayer(layer),
                            child: Container(
                              height: trackHeight,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? color.withAlpha(35)
                                    : const Color(0xFF0F172A),
                                border: Border(
                                  right: BorderSide(color: Colors.white.withAlpha(18)),
                                  bottom: BorderSide(color: Colors.white.withAlpha(12)),
                                ),
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 24,
                                    child: Center(
                                      child: Text('L${idx + 2}',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: color)),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(layer.type.toUpperCase(),
                                            style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.bold,
                                                color: layer.isVisible
                                                    ? Colors.white
                                                    : Colors.white38)),
                                        Text(layer.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 9.5, color: Colors.white54)),
                                      ],
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => onToggleVisibility(idx),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        layer.isVisible
                                            ? Icons.visibility_rounded
                                            : Icons.visibility_off_rounded,
                                        size: 14,
                                        color: layer.isVisible ? Colors.white70 : Colors.white24,
                                      ),
                                    ),
                                  ),
                                  InkWell(
                                    onTap: () => onDeleteLayer(idx),
                                    child: const Padding(
                                      padding: EdgeInsets.all(4),
                                      child: Icon(Icons.delete_outline_rounded,
                                          size: 14, color: Colors.redAccent),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                        Container(
                          height: trackHeight,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            border: Border(
                              right: BorderSide(color: Colors.white.withAlpha(18)),
                              bottom: BorderSide(color: Colors.white.withAlpha(12)),
                            ),
                          ),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 24,
                                child: Center(
                                  child: Text('L1',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF06B6D4))),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('VIDEO',
                                        style: TextStyle(
                                            fontSize: 10.5, fontWeight: FontWeight.bold)),
                                    Text('${videoPaths.length} clip(s)',
                                        style: const TextStyle(
                                            fontSize: 9.5, color: Colors.white54)),
                                  ],
                                ),
                              ),
                              const Icon(Icons.videocam_rounded,
                                  size: 15, color: Color(0xFF06B6D4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SizedBox(
                        width: timelineWidth,
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (d) => onSeek(d.localPosition.dx / pixelsPerSecond),
                                  onHorizontalDragUpdate: (d) =>
                                      onSeek(d.localPosition.dx / pixelsPerSecond),
                                  child: Container(
                                    height: 28,
                                    width: timelineWidth,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0B1120),
                                      border: Border(
                                          bottom: BorderSide(color: Colors.white.withAlpha(18))),
                                    ),
                                    child: CustomPaint(
                                      painter: _TimeRulerPainter(
                                        pixelsPerSecond: pixelsPerSecond,
                                        totalSeconds: totalSec,
                                      ),
                                    ),
                                  ),
                                ),
                                ...reversedLayers.map((entry) {
                                  final layer = entry.value;
                                  final isSelected = layer.id == selectedLayerId;
                                  final leftPx = layer.startSec * pixelsPerSecond;
                                  final widthPx =
                                      ((layer.endSec - layer.startSec).clamp(0.5, 9999.0)) *
                                          pixelsPerSecond;
                                  final baseColor = layer.type == 'text'
                                      ? const Color(0xFFA855F7)
                                      : layer.type == 'image'
                                          ? const Color(0xFF06B6D4)
                                          : Colors.greenAccent;

                                  return Container(
                                    height: trackHeight,
                                    width: timelineWidth,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0B1120).withAlpha(160),
                                      border: Border(
                                          bottom: BorderSide(color: Colors.white.withAlpha(12))),
                                    ),
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.translucent,
                                            onTapDown: (d) =>
                                                onSeek(d.localPosition.dx / pixelsPerSecond),
                                          ),
                                        ),
                                        Positioned(
                                          left: leftPx,
                                          top: 5,
                                          bottom: 5,
                                          width: widthPx.clamp(55.0, timelineWidth),
                                          child: MouseRegion(
                                            cursor: SystemMouseCursors.grab,
                                            child: GestureDetector(
                                              onTap: () => onSelectLayer(layer),
                                              onHorizontalDragUpdate: (details) {
                                                final deltaSec =
                                                    details.delta.dx / pixelsPerSecond;
                                                final duration = layer.endSec - layer.startSec;
                                                final newStart =
                                                    (layer.startSec + deltaSec).clamp(0.0, 9999.0);
                                                layer.startSec = newStart;
                                                layer.endSec = newStart + duration;
                                                onLayerChanged();
                                              },
                                              child: Container(
                                                decoration: BoxDecoration(
                                                  color: layer.isVisible
                                                      ? baseColor.withAlpha(isSelected ? 120 : 65)
                                                      : Colors.white10,
                                                  borderRadius: BorderRadius.circular(6),
                                                  border: Border.all(
                                                    color: isSelected
                                                        ? Colors.white
                                                        : (layer.isVisible
                                                            ? baseColor
                                                            : Colors.white24),
                                                    width: isSelected ? 2 : 1,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    const SizedBox(width: 6),
                                                    Icon(Icons.drag_indicator_rounded,
                                                        size: 13,
                                                        color: Colors.white.withAlpha(160)),
                                                    const SizedBox(width: 4),
                                                    Expanded(
                                                      child: Text(
                                                        '${layer.name} (${layer.startSec.toStringAsFixed(1)}s-${layer.endSec.toStringAsFixed(1)}s)',
                                                        maxLines: 1,
                                                        overflow: TextOverflow.ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11,
                                                          fontWeight: FontWeight.w600,
                                                          color: layer.isVisible
                                                              ? Colors.white
                                                              : Colors.white38,
                                                        ),
                                                      ),
                                                    ),
                                                    MouseRegion(
                                                      cursor: SystemMouseCursors.resizeLeftRight,
                                                      child: GestureDetector(
                                                        behavior: HitTestBehavior.opaque,
                                                        onHorizontalDragUpdate: (details) {
                                                          final deltaSec =
                                                              details.delta.dx / pixelsPerSecond;
                                                          layer.endSec =
                                                              (layer.endSec + deltaSec).clamp(
                                                                  layer.startSec + 0.5, 9999.0);
                                                          onLayerChanged();
                                                        },
                                                        child: Container(
                                                          width: 10,
                                                          height: double.infinity,
                                                          decoration: BoxDecoration(
                                                            color: Colors.white.withAlpha(140),
                                                            borderRadius:
                                                                const BorderRadius.horizontal(
                                                                    right: Radius.circular(5)),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                                Container(
                                  height: trackHeight,
                                  width: timelineWidth,
                                  padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF0B1120).withAlpha(160),
                                    border: Border(
                                        bottom: BorderSide(color: Colors.white.withAlpha(12))),
                                  ),
                                  child: Row(
                                    children: [
                                      for (int i = 0; i < videoPaths.length; i++) ...[
                                        if (i > 0)
                                          Container(
                                            margin: const EdgeInsets.symmetric(horizontal: 3),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 5, vertical: 3),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFA855F7).withAlpha(60),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(selectedTransition,
                                                style: const TextStyle(
                                                    fontSize: 9, color: Colors.white)),
                                          ),
                                        InkWell(
                                          onTap: () => onSelectVideo(videoPaths[i]),
                                          borderRadius: BorderRadius.circular(6),
                                          child: Container(
                                            width: (videoPaths.length == 1
                                                    ? (totalDur.inMilliseconds / 1000.0) *
                                                        pixelsPerSecond
                                                    : 210.0)
                                                .clamp(150.0, timelineWidth - 20),
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                            decoration: BoxDecoration(
                                              gradient: LinearGradient(
                                                colors: previewPath == videoPaths[i]
                                                    ? [
                                                        const Color(0xFF06B6D4).withAlpha(110),
                                                        const Color(0xFF06B6D4).withAlpha(45),
                                                      ]
                                                    : [
                                                        const Color(0xFF1E293B),
                                                        const Color(0xFF0F172A),
                                                      ],
                                              ),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(
                                                color: previewPath == videoPaths[i]
                                                    ? const Color(0xFF06B6D4)
                                                    : Colors.white24,
                                              ),
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(Icons.play_arrow_rounded,
                                                    size: 16, color: Color(0xFF06B6D4)),
                                                const SizedBox(width: 4),
                                                Expanded(
                                                  child: Text(
                                                    p.basename(videoPaths[i]),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 11.5,
                                                        fontWeight: FontWeight.w500),
                                                  ),
                                                ),
                                                InkWell(
                                                  onTap: () => onRemoveVideo(i),
                                                  child: const Icon(Icons.close_rounded,
                                                      size: 14, color: Colors.redAccent),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            Positioned(
                              left: playheadX,
                              top: 0,
                              bottom: 0,
                              child: IgnorePointer(
                                child: Column(
                                  children: [
                                    Container(
                                      width: 12,
                                      height: 12,
                                      transform: Matrix4.translationValues(-5, 0, 0),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFF06B6D4),
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(color: Color(0xFF06B6D4), blurRadius: 6),
                                        ],
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(width: 2, color: const Color(0xFF06B6D4)),
                                    ),
                                  ],
                                ),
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
        ],
      ),
    );
  }
}

class _TimeRulerPainter extends CustomPainter {
  final double pixelsPerSecond;
  final double totalSeconds;

  _TimeRulerPainter({required this.pixelsPerSecond, required this.totalSeconds});

  @override
  void paint(Canvas canvas, Size size) {
    final majorPaint = Paint()
      ..color = Colors.white38
      ..strokeWidth = 1.2;
    final minorPaint = Paint()
      ..color = Colors.white12
      ..strokeWidth = 1.0;

    final step = pixelsPerSecond >= 40 ? 1 : (pixelsPerSecond >= 20 ? 5 : 10);

    for (int sec = 0; sec <= totalSeconds.ceil(); sec++) {
      final x = sec * pixelsPerSecond;
      if (x > size.width) break;

      final isMajor = sec % step == 0;
      canvas.drawLine(
        Offset(x, isMajor ? size.height - 12 : size.height - 6),
        Offset(x, size.height),
        isMajor ? majorPaint : minorPaint,
      );

      if (isMajor) {
        final mins = (sec ~/ 60).toString().padLeft(2, '0');
        final secs = (sec % 60).toString().padLeft(2, '0');
        final tp = TextPainter(
          text: TextSpan(
            text: '$mins:$secs',
            style: const TextStyle(color: Colors.white54, fontSize: 10, fontFamily: 'Consolas'),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x + 3, 4));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) {
    return oldDelegate.pixelsPerSecond != pixelsPerSecond ||
        oldDelegate.totalSeconds != totalSeconds;
  }
}
