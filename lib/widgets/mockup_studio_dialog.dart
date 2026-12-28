import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path/path.dart' as p;

import 'color_picker_dialog.dart';

class MockupStudioDialog extends StatefulWidget {
  final Uint8List artworkPng;

  const MockupStudioDialog({super.key, required this.artworkPng});

  @override
  State<MockupStudioDialog> createState() => _MockupStudioDialogState();
}

class _MockupStudioDialogState extends State<MockupStudioDialog> {
  final _previewKey = GlobalKey();
  final _videoTitleController =
      TextEditingController(text: 'Your video title goes here');
  final _channelController = TextEditingController(text: 'Creator Studio');
  final _viewsController = TextEditingController(text: '24K');
  final _durationController = TextEditingController(text: '12:45');
  String _mockup = 'iphone';
  Color _backgroundColorA = const Color(0xFF172554);
  Color _backgroundColorB = const Color(0xFF312E81);
  bool _gradientBackground = true;
  double _tiltX = 0.0;
  double _tiltY = 0.0;
  double _perspective = 0.001;
  double _glare = 0.28;
  double _shadow = 0.58;
  bool _youtubeDarkMode = false;
  bool _exporting = false;
  String? _status;

  @override
  void dispose() {
    _videoTitleController.dispose();
    _channelController.dispose();
    _viewsController.dispose();
    _durationController.dispose();
    super.dispose();
  }

  Future<void> _pickBackgroundColor(bool second) async {
    final color = await showStudioColorPickerDialog(
      context,
      initialColor: second ? _backgroundColorB : _backgroundColorA,
      title: second ? 'Background Color 2' : 'Background Color 1',
    );
    if (color == null || !mounted) return;
    setState(() {
      if (second) {
        _backgroundColorB = color;
      } else {
        _backgroundColorA = color;
      }
    });
  }

  Future<void> _exportPng() async {
    final path = await FilePicker.platform.saveFile(
      dialogTitle: 'Export High-Resolution Mockup PNG',
      fileName: 'image-studio-mockup.png',
      type: FileType.custom,
      allowedExtensions: const ['png'],
    );
    if (path == null || !mounted) return;
    setState(() {
      _exporting = true;
      _status = 'Rendering high-resolution PNG...';
    });
    ui.Image? image;
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _previewKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null || !boundary.hasSize) {
        throw StateError('Mockup preview is not ready to export.');
      }
      image = await boundary.toImage(pixelRatio: 3.0);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Could not encode the mockup PNG.');
      var outputPath = path;
      if (p.extension(outputPath).toLowerCase() != '.png') {
        outputPath = p.setExtension(outputPath, '.png');
      }
      await File(outputPath).writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      if (mounted) setState(() => _status = 'Saved ${p.basename(outputPath)}');
    } catch (error) {
      if (mounted) setState(() => _status = 'Export failed: $error');
    } finally {
      image?.dispose();
      if (mounted) setState(() => _exporting = false);
    }
  }

  Widget _artwork({BoxFit fit = BoxFit.cover}) => Image.memory(
        widget.artworkPng,
        fit: fit,
        filterQuality: FilterQuality.high,
      );

  Widget _buildIPhone() {
    return Container(
      width: 260,
      height: 468,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: const Color(0xFF090B10),
        borderRadius: BorderRadius.circular(46),
        border: Border.all(color: const Color(0xFF6B7280), width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.18 + _shadow * 0.42),
            blurRadius: 12 + _shadow * 38,
            offset: Offset(0, 10 + _shadow * 24),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(37),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Container(color: const Color(0xFF111827), child: _artwork()),
            Positioned(
              top: 9,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  width: 76,
                  height: 20,
                  decoration: BoxDecoration(
                    color: const Color(0xFF050608),
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
            ),
            Positioned(
              bottom: 8,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  width: 82,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.88),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLaptop() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 650,
          height: 365,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF111318),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF687080), width: 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.18 + _shadow * 0.42),
                blurRadius: 12 + _shadow * 34,
                offset: Offset(0, 10 + _shadow * 22),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Container(color: const Color(0xFF111827), child: _artwork()),
          ),
        ),
        Container(
          width: 730,
          height: 18,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF737B88), Color(0xFF353B46), Color(0xFF929AA6)],
            ),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(22),
              top: Radius.circular(3),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.12 + _shadow * 0.28),
                blurRadius: 8 + _shadow * 20,
                offset: Offset(0, 7 + _shadow * 15),
              ),
            ],
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: Container(
              width: 110,
              height: 4,
              decoration: const BoxDecoration(
                color: Color(0xFF252A33),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildYouTubeFeed() {
    final title = _videoTitleController.text.trim();
    final channel = _channelController.text.trim();
    final views = _viewsController.text.trim();
    final duration = _durationController.text.trim();
    final displayChannel = channel.isEmpty ? 'Channel' : channel;
    final displayViews = views.isEmpty ? '0' : views;
    final pageColor =
        _youtubeDarkMode ? const Color(0xFF0F0F0F) : const Color(0xFFF8FAFC);
    final titleColor =
        _youtubeDarkMode ? const Color(0xFFF1F1F1) : const Color(0xFF202124);
    final detailColor =
        _youtubeDarkMode ? const Color(0xFFAAAAAA) : const Color(0xFF60656D);
    return Container(
      width: 690,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: pageColor,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.12 + _shadow * 0.32),
            blurRadius: 10 + _shadow * 36,
            offset: Offset(0, 8 + _shadow * 22),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(
                Icons.menu_rounded,
                color: _youtubeDarkMode
                    ? const Color(0xFFE5E7EB)
                    : const Color(0xFF25272C),
              ),
              const SizedBox(width: 14),
              const Icon(Icons.play_circle_fill_rounded,
                  color: Color(0xFFFF0033), size: 26),
              const SizedBox(width: 5),
              Text(
                'YouTube',
                style: TextStyle(
                  color: titleColor,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Container(
                width: 195,
                height: 27,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: _youtubeDarkMode
                        ? const Color(0xFF3F3F3F)
                        : const Color(0xFFD1D5DB),
                  ),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              const SizedBox(width: 12),
              const CircleAvatar(
                  radius: 13, backgroundColor: Color(0xFF8B5CF6)),
            ],
          ),
          const SizedBox(height: 18),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 290,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              _artwork(),
                              Positioned(
                                right: 6,
                                bottom: 6,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.86),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 5, vertical: 3),
                                    child: Text(
                                      duration.isEmpty ? '0:00' : duration,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const CircleAvatar(
                              radius: 16, backgroundColor: Color(0xFF60A5FA)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                    title.isEmpty ? 'Untitled video' : title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: titleColor,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700)),
                                const SizedBox(height: 4),
                                Text(
                                    '$displayChannel  •  $displayViews views  •  2 days ago',
                                    style: TextStyle(
                                        color: detailColor,
                                        fontSize: 9)),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    children: [
                      for (var i = 0; i < 2; i++) ...[
                        Expanded(
                          child: Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child: _artwork(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Recommended video\n\nCreator Channel • 12K views',
                                  style: TextStyle(
                                      color: detailColor, fontSize: 9),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (i == 0) const SizedBox(height: 10),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTiltedCard() {
    return Transform.rotate(
      angle: -0.105,
      child: Container(
        width: 345,
        height: 435,
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: const Color(0xFFFCFCFD),
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.18 + _shadow * 0.45),
              blurRadius: 12 + _shadow * 42,
              offset: Offset(0, 10 + _shadow * 30),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: _artwork(),
        ),
      ),
    );
  }

  Widget _buildScene() {
    final content = switch (_mockup) {
      'laptop' => _buildLaptop(),
      'youtube' => _buildYouTubeFeed(),
      'card' => _buildTiltedCard(),
      _ => _buildIPhone(),
    };
    return RepaintBoundary(
      key: _previewKey,
      child: SizedBox(
        width: 920,
        height: 500,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _gradientBackground
                      ? [_backgroundColorA, _backgroundColorB]
                      : [_backgroundColorA, _backgroundColorA],
                ),
              ),
            ),
            Center(
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, _perspective)
                  ..rotateX(_tiltX * math.pi / 180)
                  ..rotateY(_tiltY * math.pi / 180),
                child: content,
              ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _MockupLightingPainter(
                    glare: _glare,
                    shadow: _shadow,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _metadataField(
    TextEditingController controller,
    String label,
    double width,
  ) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        enabled: !_exporting,
        onChanged: (_) => setState(() {}),
        style: const TextStyle(color: Color(0xFFE5E7EB), fontSize: 10.5),
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _backgroundColorButton(
    String label,
    Color color,
    VoidCallback onTap,
  ) {
    return OutlinedButton(
      onPressed: _exporting ? null : onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 15,
            height: 15,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: Colors.white54),
            ),
          ),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 9.5)),
        ],
      ),
    );
  }

  Widget _settingSlider(
    String label,
    double value,
    double min,
    double max,
    ValueChanged<double> onChanged, {
    int? divisions,
    String suffix = '',
  }) {
    return SizedBox(
      width: 132,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label ${value.toStringAsFixed(2)}$suffix',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 9),
          ),
          SizedBox(
            height: 24,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
              ),
              child: Slider(
                value: value,
                min: min,
                max: max,
                divisions: divisions,
                onChanged: _exporting ? null : onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF1E1F23),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF32353D)),
      ),
      title: const Row(
        children: [
          Icon(Icons.devices_rounded, color: Color(0xFFA78BFA), size: 20),
          SizedBox(width: 9),
          Text('Vector Mockup Studio',
              style: TextStyle(color: Color(0xFFE5E7EB), fontSize: 16)),
        ],
      ),
      content: SizedBox(
        width: 920,
        height: 565,
        child: Column(
          children: [
            Wrap(
              spacing: 7,
              children: [
                for (final option in const [
                  ('iphone', 'iPhone'),
                  ('laptop', 'Laptop'),
                  ('youtube', 'YouTube Feed'),
                  ('card', 'Tilted Card'),
                ])
                  ChoiceChip(
                    label: Text(option.$2, style: const TextStyle(fontSize: 11)),
                    selected: _mockup == option.$1,
                    onSelected: _exporting
                        ? null
                        : (_) => setState(() {
                              _mockup = option.$1;
                              _status = null;
                            }),
                  ),
              ],
            ),
            if (_mockup == 'youtube') ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 7,
                runSpacing: 5,
                children: [
                  _metadataField(_videoTitleController, 'Video title', 225),
                  _metadataField(_channelController, 'Channel', 155),
                  _metadataField(_viewsController, 'Views', 115),
                  _metadataField(_durationController, 'Duration', 105),
                  ChoiceChip(
                    label: Text(
                      _youtubeDarkMode ? 'Dark theme' : 'Light theme',
                      style: const TextStyle(fontSize: 9),
                    ),
                    selected: _youtubeDarkMode,
                    onSelected: _exporting
                        ? null
                        : (value) =>
                            setState(() => _youtubeDarkMode = value),
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 3,
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Backdrop',
                    style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 9.5)),
                _backgroundColorButton(
                  'Color 1',
                  _backgroundColorA,
                  () => _pickBackgroundColor(false),
                ),
                if (_gradientBackground)
                  _backgroundColorButton(
                    'Color 2',
                    _backgroundColorB,
                    () => _pickBackgroundColor(true),
                  ),
                ChoiceChip(
                  label: Text(_gradientBackground ? 'Gradient' : 'Solid',
                      style: const TextStyle(fontSize: 9)),
                  selected: _gradientBackground,
                  onSelected: _exporting
                      ? null
                      : (selected) =>
                          setState(() => _gradientBackground = selected),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
                _settingSlider(
                  'Tilt X',
                  _tiltX,
                  -25,
                  25,
                  (value) => setState(() => _tiltX = value),
                  divisions: 50,
                  suffix: '°',
                ),
                _settingSlider(
                  'Tilt Y',
                  _tiltY,
                  -25,
                  25,
                  (value) => setState(() => _tiltY = value),
                  divisions: 50,
                  suffix: '°',
                ),
                _settingSlider(
                  'Perspective',
                  _perspective,
                  0,
                  0.003,
                  (value) => setState(() => _perspective = value),
                  divisions: 30,
                ),
                _settingSlider(
                  'Glare',
                  _glare,
                  0,
                  1,
                  (value) => setState(() => _glare = value),
                  divisions: 20,
                ),
                _settingSlider(
                  'Shadow',
                  _shadow,
                  0,
                  1,
                  (value) => setState(() => _shadow = value),
                  divisions: 20,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Center(
                child: FittedBox(
                  fit: BoxFit.contain,
                  child: _buildScene(),
                ),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 6),
              Text(_status!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: Color(0xFF9CA3AF), fontSize: 10.5)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _exporting ? null : () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: _exporting ? null : _exportPng,
          icon: const Icon(Icons.file_download_outlined, size: 16),
          label: Text(_exporting ? 'Exporting…' : 'Export High-Res PNG'),
        ),
      ],
    );
  }
}

class _MockupLightingPainter extends CustomPainter {
  final double glare;
  final double shadow;

  const _MockupLightingPainter({required this.glare, required this.shadow});

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    if (glare > 0) {
      canvas.drawRect(
        bounds,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = ui.Gradient.radial(
            Offset(size.width * 0.28, size.height * 0.12),
            size.longestSide * 0.85,
            [
              Color.fromRGBO(255, 255, 255, glare * 0.22),
              Colors.transparent,
            ],
            const [0.0, 1.0],
          ),
      );
    }
    if (shadow > 0) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = ui.Gradient.radial(
            Offset(size.width / 2, size.height / 2),
            size.longestSide * 0.78,
            [
              Colors.transparent,
              Colors.black.withOpacity(shadow * 0.32),
            ],
            const [0.42, 1.0],
          ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MockupLightingPainter oldDelegate) =>
      glare != oldDelegate.glare || shadow != oldDelegate.shadow;
}
