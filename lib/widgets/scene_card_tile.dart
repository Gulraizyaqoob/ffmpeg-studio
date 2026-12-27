import 'dart:io';
import 'package:flutter/material.dart';
import '../models/documentary_project.dart';
import 'color_picker_dialog.dart';

/// Compact per-scene card for Documentary Studio showing thumbnail preview,
/// narration line, motion preset override, seed, and Regenerate / Swap actions.
class SceneCardTile extends StatelessWidget {
  final DocumentaryScene scene;
  final bool isBusy;
  final ValueChanged<DocumentaryMotionPreset> onMotionChanged;
  final VoidCallback onRegenerate;
  final VoidCallback onSwapLocalImage;

  const SceneCardTile({
    super.key,
    required this.scene,
    required this.isBusy,
    required this.onMotionChanged,
    required this.onRegenerate,
    required this.onSwapLocalImage,
  });

  Color _statusColor() {
    switch (scene.status) {
      case 'clip_ready':
        return const Color(0xFF10B981);
      case 'upscaled_4k':
        return const Color(0xFF06B6D4);
      case 'image_ready':
        return const Color(0xFF3B82F6);
      case 'generating':
        return const Color(0xFFF59E0B);
      case 'error':
        return const Color(0xFFEF4444);
      default:
        return Colors.white38;
    }
  }

  String _statusLabel() {
    switch (scene.status) {
      case 'clip_ready':
        return 'CLIP READY';
      case 'upscaled_4k':
        return '4K UHD';
      case 'image_ready':
        return 'RAW IMG';
      case 'generating':
        return 'GENERATING';
      case 'error':
        return 'ERROR';
      default:
        return 'PENDING';
    }
  }

  @override
  Widget build(BuildContext context) {
    final th = StudioTheme.current;
    final imgPath = scene.bestPreviewImagePath;
    final hasImg = imgPath != null && File(imgPath).existsSync();
    final stColor = _statusColor();

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: th.bgInput,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: stColor.withValues(alpha: 0.38)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'SCENE ${scene.paddedNum}',
                  style: const TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF67E8F9),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${scene.timestamp} (${scene.durationSec.toStringAsFixed(1)}s)',
                style: const TextStyle(fontSize: 9.5, color: Colors.white60),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: stColor.withValues(alpha: 0.20),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _statusLabel(),
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: stColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: Container(
                  width: 96,
                  height: 54,
                  color: Colors.black54,
                  child: hasImg
                      ? Image.file(
                          File(imgPath),
                          key: ValueKey(
                            '${imgPath}_${File(imgPath).lastModifiedSync().millisecondsSinceEpoch}',
                          ),
                          fit: BoxFit.cover,
                          cacheWidth: 240,
                        )
                      : const Center(
                          child: Icon(
                            Icons.image_outlined,
                            size: 20,
                            color: Colors.white24,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      scene.narrationLine.isNotEmpty
                          ? scene.narrationLine
                          : scene.visualPlan,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Colors.white,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Seed: ${scene.seed} • ${scene.imagePrompt}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9,
                        color: Colors.white54,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (scene.errorMessage != null && scene.errorMessage!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              scene.errorMessage!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 9, color: Colors.redAccent),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<DocumentaryMotionPreset>(
                  value: scene.motionPreset,
                  isDense: true,
                  isExpanded: true,
                  dropdownColor: th.bgPanel,
                  style: const TextStyle(fontSize: 10, color: Colors.white),
                  decoration: const InputDecoration(
                    labelText: 'Motion Preset',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  ),
                  items: DocumentaryMotionPreset.values
                      .map((m) => DropdownMenuItem(
                            value: m,
                            child: Text(
                              m.label,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 10),
                            ),
                          ))
                      .toList(),
                  onChanged: isBusy
                      ? null
                      : (v) {
                          if (v != null) onMotionChanged(v);
                        },
                ),
              ),
              const SizedBox(width: 5),
              Tooltip(
                message: 'Regenerate Scene ${scene.sceneNumber} (Edit Prompt & New Seed)',
                child: OutlinedButton.icon(
                  onPressed: isBusy ? null : onRegenerate,
                  style: OutlinedButton.styleFrom(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    minimumSize: const Size(0, 30),
                  ),
                  icon: const Icon(Icons.refresh_rounded, size: 13),
                  label: Text(
                    'Regen #${scene.sceneNumber}',
                    style: const TextStyle(fontSize: 9.5),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Tooltip(
                message: 'Swap with local image file',
                child: IconButton(
                  onPressed: isBusy ? null : onSwapLocalImage,
                  icon: const Icon(
                    Icons.folder_open_rounded,
                    size: 15,
                    color: Colors.white70,
                  ),
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 26, minHeight: 28),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
