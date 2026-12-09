import 'package:flutter/material.dart';
import '../services/ffmpeg_service.dart';

class PropertiesPanel extends StatelessWidget {
  final TimelineLayer? layer;
  final double totalSec;
  final TextEditingController textController;
  final VoidCallback onChanged;
  final VoidCallback onDelete;
  final void Function(String type) onAddLayer;

  const PropertiesPanel({
    super.key,
    required this.layer,
    required this.totalSec,
    required this.textController,
    required this.onChanged,
    required this.onDelete,
    required this.onAddLayer,
  });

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
                  fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF22D3EE))),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = layer;
    if (l == null) {
      return _card(
        'Layer Properties Inspector',
        Column(
          children: [
            const SizedBox(height: 16),
            Icon(Icons.open_with_rounded, size: 40, color: Colors.white.withAlpha(60)),
            const SizedBox(height: 12),
            const Text('No Layer Selected',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            const Text(
              'Click any layer on the timeline or inside the video preview to edit its properties and drag it freely (X, Y).',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.white54),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onAddLayer('image'),
                    icon: const Icon(Icons.image_rounded, size: 15),
                    label: const Text('+ Logo/Image'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => onAddLayer('text'),
                    icon: const Icon(Icons.title_rounded, size: 15),
                    label: const Text('+ Text'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    final duration = (l.endSec - l.startSec).clamp(0.5, 9999.0);

    return _card(
      'Selected ${l.type.toUpperCase()} Layer Properties',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(l.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                tooltip: 'Delete Layer',
                icon: const Icon(Icons.delete_outline_rounded,
                    color: Colors.redAccent, size: 18),
                onPressed: onDelete,
              ),
            ],
          ),
          const Divider(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Start Time:', style: TextStyle(fontSize: 12)),
              Text('${l.startSec.toStringAsFixed(1)} s',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
            ],
          ),
          Slider(
            value: l.startSec.clamp(0.0, totalSec),
            min: 0.0,
            max: totalSec,
            activeColor: const Color(0xFF06B6D4),
            onChanged: (v) {
              l.startSec = v;
              l.endSec = v + duration;
              onChanged();
            },
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Duration:', style: TextStyle(fontSize: 12)),
              Text('${duration.toStringAsFixed(1)} s',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFA855F7))),
            ],
          ),
          Slider(
            value: duration.clamp(0.5, totalSec),
            min: 0.5,
            max: totalSec.clamp(5.0, 300.0),
            activeColor: const Color(0xFFA855F7),
            onChanged: (v) {
              l.endSec = l.startSec + v;
              onChanged();
            },
          ),
          if (l.type == 'text') ...[
            const SizedBox(height: 6),
            TextField(
              controller: textController,
              decoration: const InputDecoration(labelText: 'Edit Text (Live)'),
              onChanged: (v) {
                l.content = v;
                l.name = v.isEmpty ? 'Text' : v;
                onChanged();
              },
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: l.color,
              decoration: const InputDecoration(labelText: 'Text Color'),
              items: const [
                DropdownMenuItem(value: 'white', child: Text('White')),
                DropdownMenuItem(value: 'yellow', child: Text('Yellow')),
                DropdownMenuItem(value: 'cyan', child: Text('Cyan')),
                DropdownMenuItem(value: 'red', child: Text('Red')),
                DropdownMenuItem(value: 'black', child: Text('Black')),
              ],
              onChanged: (v) {
                l.color = v ?? 'white';
                onChanged();
              },
            ),
          ],
          if (l.type != 'audio') ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('X Position (Horizontal):', style: TextStyle(fontSize: 12)),
                Text('${(l.xPos * 100).round()}%',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
              ],
            ),
            Slider(
              value: l.xPos,
              min: 0.0,
              max: 1.0,
              activeColor: const Color(0xFF06B6D4),
              onChanged: (v) {
                l.xPos = v;
                l.position = 'custom';
                onChanged();
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Y Position (Vertical):', style: TextStyle(fontSize: 12)),
                Text('${(l.yPos * 100).round()}%',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFA855F7))),
              ],
            ),
            Slider(
              value: l.yPos,
              min: 0.0,
              max: 1.0,
              activeColor: const Color(0xFFA855F7),
              onChanged: (v) {
                l.yPos = v;
                l.position = 'custom';
                onChanged();
              },
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in const [
                  ('Top-L', 'top_left'),
                  ('Center', 'center'),
                  ('Top-R', 'top_right'),
                  ('Bot-L', 'bottom_left'),
                  ('Bottom', 'bottom'),
                  ('Bot-R', 'bottom_right'),
                ])
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      final xy = TimelineLayer.presetToXY(preset.$2);
                      l.position = preset.$2;
                      l.xPos = xy.$1;
                      l.yPos = xy.$2;
                      onChanged();
                    },
                    child: Text(preset.$1, style: const TextStyle(fontSize: 10.5)),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(l.type == 'image' ? 'Image Width:' : 'Font Size:',
                    style: const TextStyle(fontSize: 12)),
                Text('${l.size} px',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4))),
              ],
            ),
            Slider(
              value: l.size.toDouble().clamp(
                  l.type == 'image' ? 40.0 : 16.0,
                  l.type == 'image' ? 600.0 : 120.0),
              min: l.type == 'image' ? 40.0 : 16.0,
              max: l.type == 'image' ? 600.0 : 120.0,
              activeColor: const Color(0xFF06B6D4),
              onChanged: (v) {
                l.size = v.round();
                onChanged();
              },
            ),
          ],
        ],
      ),
    );
  }
}
