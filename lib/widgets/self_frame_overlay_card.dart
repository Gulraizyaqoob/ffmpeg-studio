import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../services/self_frame_overlay_service.dart';
import 'color_picker_dialog.dart';

/// Modular UI card for the Self-Frame Overlay Generator:
/// Extracts crisp frames from key moments of the source video itself and builds
/// stylized rounded overlay cards / animated picture-in-picture callouts.
class SelfFrameOverlayCard extends StatefulWidget {
  final bool isProcessing;
  final String? activeVideoPath;
  final double currentLocalSec;
  final void Function(bool busy, String status, double progress) onStatusUpdate;
  final Future<void> Function(String pngPath) onCardPngReady;
  final Future<void> Function(String videoPath, {required bool replaceInPlace})
      onPipVideoReady;
  final void Function(String outputPath) onOutputReady;

  const SelfFrameOverlayCard({
    super.key,
    required this.isProcessing,
    required this.activeVideoPath,
    required this.currentLocalSec,
    required this.onStatusUpdate,
    required this.onCardPngReady,
    required this.onPipVideoReady,
    required this.onOutputReady,
  });

  @override
  State<SelfFrameOverlayCard> createState() => _SelfFrameOverlayCardState();
}

class _SelfFrameOverlayCardState extends State<SelfFrameOverlayCard> {
  String _presetId = SelfFrameOverlayService.presets.first.id;
  int _autoCards = 3;
  bool _replaceInPlace = true;

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final vid = widget.activeVideoPath;
    final hasVideo = vid != null && File(vid).existsSync();
    final busy = widget.isProcessing;
    final activePreset = SelfFrameOverlayService.presetById(_presetId);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: th.bgSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF06B6D4).withValues(alpha: 0.42),
        ),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: false,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          leading: const Icon(
            Icons.picture_in_picture_alt_rounded,
            size: 16,
            color: Color(0xFF22D3EE),
          ),
          title: const Row(
            children: [
              Expanded(
                child: Text(
                  'Self-Frame Overlay Generator',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'ZERO COST',
                style: TextStyle(
                  fontSize: 8.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF67E8F9),
                ),
              ),
            ],
          ),
          children: [
            const Text(
              'Extracts crisp frames from key moments of your own video into rounded PIP overlay cards — no external image scraping.',
              style: TextStyle(fontSize: 9.5, color: Colors.white60),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<String>(
              value: _presetId,
              isDense: true,
              isExpanded: true,
              dropdownColor: th.bgPanel,
              style: const TextStyle(fontSize: 11, color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Rounded Card Style',
                isDense: true,
              ),
              items: SelfFrameOverlayService.presets
                  .map((pr) => DropdownMenuItem(
                        value: pr.id,
                        child: Text(pr.name, overflow: TextOverflow.ellipsis),
                      ))
                  .toList(),
              onChanged: busy
                  ? null
                  : (v) => setState(
                      () => _presetId = v ?? SelfFrameOverlayService.presets.first.id),
            ),
            const SizedBox(height: 3),
            Text(
              activePreset.description,
              style: const TextStyle(fontSize: 9.5, color: Colors.white54),
            ),
            Row(
              children: [
                const Text(
                  'Auto Key Cards',
                  style: TextStyle(fontSize: 10.5, color: Colors.white70),
                ),
                Expanded(
                  child: Slider(
                    value: _autoCards.toDouble(),
                    min: 1.0,
                    max: 6.0,
                    divisions: 5,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => _autoCards = v.round()),
                  ),
                ),
                Text(
                  '$_autoCards',
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF67E8F9),
                  ),
                ),
              ],
            ),
            StudioCompactToggle(
              label: 'Replace Active V1 Clip on PIP Render',
              value: _replaceInPlace,
              activeColor: const Color(0xFF06B6D4),
              enabled: !busy,
              onChanged: (v) => setState(() => _replaceInPlace = v),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: (busy || !hasVideo)
                        ? null
                        : () async {
                            widget.onStatusUpdate(
                              true,
                              'Creating rounded self-frame card PNG...',
                              0.20,
                            );
                            try {
                              final png = await SelfFrameOverlayService
                                  .generateRoundedCardPng(
                                videoPath: vid,
                                extractAtSec: widget.currentLocalSec,
                                presetId: _presetId,
                                onProgress: (m, pr) =>
                                    widget.onStatusUpdate(true, m, pr),
                              );
                              if (!mounted) return;
                              widget.onOutputReady(png);
                              await widget.onCardPngReady(png);
                              widget.onStatusUpdate(
                                false,
                                'Added Rounded Self-Frame Card to V2: ${p.basename(png)}',
                                1.0,
                              );
                            } catch (e) {
                              if (!mounted) return;
                              widget.onStatusUpdate(
                                false,
                                'Self-Frame Card Error: ${e.toString().replaceFirst("Exception: ", "")}',
                                0.0,
                              );
                            }
                          },
                    icon: const Icon(Icons.crop_free_rounded, size: 13.5),
                    label: const Text(
                      'Card -> V2',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: (busy || !hasVideo)
                        ? null
                        : () async {
                            widget.onStatusUpdate(
                              true,
                              'Rendering Animated Self-Frame PIP Cards...',
                              0.08,
                            );
                            try {
                              final out = await SelfFrameOverlayService
                                  .renderSelfFramePipVideo(
                                videoPath: vid,
                                autoCardCount: _autoCards,
                                presetId: _presetId,
                                onProgress: (m, pr) =>
                                    widget.onStatusUpdate(true, m, pr),
                              );
                              if (!mounted) return;
                              widget.onOutputReady(out);
                              await widget.onPipVideoReady(
                                out,
                                replaceInPlace: _replaceInPlace,
                              );
                              widget.onStatusUpdate(
                                false,
                                'Self-Frame PIP Ready: ${p.basename(out)}',
                                1.0,
                              );
                            } catch (e) {
                              if (!mounted) return;
                              widget.onStatusUpdate(
                                false,
                                'Self-Frame PIP Error: ${e.toString().replaceFirst("Exception: ", "")}',
                                0.0,
                              );
                            }
                          },
                    icon: const Icon(Icons.auto_awesome_mosaic_rounded, size: 14),
                    label: const Text(
                      'Render PIP',
                      style: TextStyle(fontSize: 10.5),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
