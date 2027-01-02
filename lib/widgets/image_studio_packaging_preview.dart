// Image Studio Pro — Packaging Preview (YouTube Thumbnail & Title Tester)
// Built-in Flutter + dart:ui only. No extra packages required.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

// ---------------------------------------------------------------------------
// Public entry point & toolbar button
// ---------------------------------------------------------------------------

/// Opens the lightweight YouTube Packaging Preview dialog.
Future<void> showImageStudioPackagingPreview({
  required BuildContext context,
  required Future<ui.Image?> Function() captureCanvasImage,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withAlpha(176),
    builder: (_) => _PackagingPreviewDialog(captureCanvasImage: captureCanvasImage),
  );
}

/// Compact toolbar button that opens the Packaging Preview dialog.
class ImageStudioPackagingPreviewButton extends StatelessWidget {
  final Future<ui.Image?> Function() captureCanvasImage;
  final EdgeInsetsGeometry margin;

  const ImageStudioPackagingPreviewButton({
    super.key,
    required this.captureCanvasImage,
    this.margin = const EdgeInsets.only(right: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Tooltip(
        message: 'YouTube Thumbnail & Title Tester (Safe Zones + Mobile Cut Check)',
        child: Material(
          color: const Color(0xFF2A2D36),
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: () => showImageStudioPackagingPreview(
              context: context,
              captureCanvasImage: captureCanvasImage,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: const Color(0xFF3C424F)),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.phone_iphone_rounded,
                      size: 14, color: Color(0xFF8AB4F8)),
                  SizedBox(width: 5),
                  Text(
                    'Packaging Preview',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFFE8EAED),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Palette / shared constants
// ---------------------------------------------------------------------------

const Color _kDialogBg = Color(0xFF1B1D22);
const Color _kDialogCard = Color(0xFF262A32);
const Color _kDialogField = Color(0xFF1D2026);
const Color _kDialogBorder = Color(0xFF3A3F4B);
const Color _kDialogText = Color(0xFFE8EAED);
const Color _kDialogMuted = Color(0xFF9AA0A6);
const Color _kDialogHint = Color(0xFF7C828D);
const Color _kAccent = Color(0xFF8AB4F8);
const Color _kGreen = Color(0xFF4CAF50);
const Color _kAmber = Color(0xFFFFB300);
const Color _kRedOrange = Color(0xFFFF6B4A);

const Color _kYtDarkBg = Color(0xFF0F0F0F);
const Color _kYtLightBg = Color(0xFFFFFFFF);
const Color _kYtDarkText = Color(0xFFF1F1F1);
const Color _kYtDarkSecondary = Color(0xFFAAAAAA);
const Color _kYtLightText = Color(0xFF0F0F0F);
const Color _kYtLightSecondary = Color(0xFF606060);

const List<Color> _kSlotColors = <Color>[
  Color(0xFF8AB4F8),
  Color(0xFFF28B82),
  Color(0xFF81C995),
  Color(0xFFFDD663),
];

const double _kMobileFeedWidth = 360;
const double _kMobileCardPad = 12;
const double _kMobileAvatarSize = 36;
const double _kMobileAvatarGap = 12;

/// Exact title column width inside the 360px Mobile Feed card:
/// 360 - 2*12 padding - 36 avatar - 12 avatar gap = 288.
const double _kMobileTitleWidth =
    _kMobileFeedWidth - _kMobileCardPad * 2 - _kMobileAvatarSize - _kMobileAvatarGap;

const TextStyle _kMobileTitleStyle = TextStyle(
  fontSize: 14,
  fontWeight: FontWeight.w500,
  height: 1.3,
);

const TextStyle _kCardMetaStyle = TextStyle(
  fontSize: 12,
  height: 1.25,
);

const ColorFilter _kGrayscaleFilter = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 1, 0,
]);

final RegExp _kRtlPattern = RegExp(
  r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]',
);

TextDirection _directionFor(String text) =>
    _kRtlPattern.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr;

InputDecoration _fieldDecoration(String hint) {
  return InputDecoration(
    hintText: hint,
    hintStyle: const TextStyle(fontSize: 11.5, color: _kDialogHint),
    isDense: true,
    filled: true,
    fillColor: _kDialogField,
    contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: const BorderSide(color: _kDialogBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: const BorderSide(color: _kAccent, width: 1.2),
    ),
  );
}

// ---------------------------------------------------------------------------
// Slot model
// ---------------------------------------------------------------------------

class _PackagingSlot {
  final TextEditingController titleController;
  final TextEditingController durationController;
  ui.Image? image;

  _PackagingSlot()
      : titleController = TextEditingController(),
        durationController = TextEditingController(text: '10:24');

  void dispose() {
    titleController.dispose();
    durationController.dispose();
    image?.dispose();
    image = null;
  }
}

class _TitleCutResult {
  final int charCount;
  final bool exceeded;
  final String visibleText;
  final String hiddenText;
  final TextDirection direction;

  const _TitleCutResult({
    required this.charCount,
    required this.exceeded,
    required this.visibleText,
    required this.hiddenText,
    required this.direction,
  });

  bool get nearCut => !exceeded && charCount > 50;
  bool get fits => !exceeded && charCount <= 50;
}

// ---------------------------------------------------------------------------
// Dialog
// ---------------------------------------------------------------------------

class _PackagingPreviewDialog extends StatefulWidget {
  final Future<ui.Image?> Function() captureCanvasImage;

  const _PackagingPreviewDialog({required this.captureCanvasImage});

  @override
  State<_PackagingPreviewDialog> createState() => _PackagingPreviewDialogState();
}

class _PackagingPreviewDialogState extends State<_PackagingPreviewDialog> {
  final List<_PackagingSlot> _slots = List<_PackagingSlot>.generate(
    4,
    (_) => _PackagingSlot(),
  );
  final Set<int> _loadingSlots = <int>{};

  final TextEditingController _channelController =
      TextEditingController(text: 'Your Channel');
  final TextEditingController _viewsController =
      TextEditingController(text: '12K views • 2 hours ago');

  bool _desktopFeed = true;
  bool _dark = true;
  bool _squint = false;
  bool _grayscale = false;
  bool _safeZones = false;

  @override
  void dispose() {
    for (final slot in _slots) {
      slot.dispose();
    }
    _channelController.dispose();
    _viewsController.dispose();
    super.dispose();
  }

  void _showNotice(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(message, style: const TextStyle(fontSize: 12)),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _setSlotImage(int index, ui.Image image) {
    if (!mounted) {
      image.dispose();
      return;
    }
    final old = _slots[index].image;
    setState(() {
      _slots[index].image = image;
    });
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
      });
    }
  }

  Future<ui.Image> _shrinkForPreview(ui.Image src, {int maxDimension = 1280}) async {
    final longest = math.max(src.width, src.height);
    if (longest <= maxDimension) return src;

    ui.Picture? picture;
    try {
      final scale = maxDimension / longest;
      final w = math.max(1, (src.width * scale).round());
      final h = math.max(1, (src.height * scale).round());
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
      );
      final paint = Paint()..filterQuality = FilterQuality.high;
      canvas.drawImageRect(
        src,
        Rect.fromLTWH(0, 0, src.width.toDouble(), src.height.toDouble()),
        Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
        paint,
      );
      picture = recorder.endRecording();
      final out = await picture.toImage(w, h);
      picture.dispose();
      picture = null;
      src.dispose();
      return out;
    } catch (_) {
      picture?.dispose();
      rethrow;
    }
  }

  Future<void> _pickSlotImage(int index) async {
    if (_loadingSlots.contains(index)) return;
    setState(() => _loadingSlots.add(index));
    ui.Image? raw;
    try {
      final res = await FilePicker.platform.pickFiles(
        dialogTitle: 'Open Packaging Preview Image (PNG, JPG, WEBP)',
        type: FileType.image,
        allowMultiple: false,
      );
      if (!mounted) return;
      if (res == null || res.files.isEmpty) return;
      final path = res.files.single.path;
      if (path == null || path.isEmpty) return;

      final bytes = await File(path).readAsBytes();
      if (!mounted) return;

      final codec = await ui.instantiateImageCodec(bytes);
      try {
        final frame = await codec.getNextFrame();
        raw = frame.image;
      } finally {
        codec.dispose();
      }
      if (!mounted) {
        raw.dispose();
        return;
      }

      final img = await _shrinkForPreview(raw);
      raw = null;
      if (!mounted) {
        img.dispose();
        return;
      }
      _setSlotImage(index, img);
    } catch (_) {
      raw?.dispose();
      if (mounted) _showNotice('Could not load that image.');
    } finally {
      if (mounted) {
        setState(() => _loadingSlots.remove(index));
      }
    }
  }

  Future<void> _useCanvasForSlot(int index) async {
    if (_loadingSlots.contains(index)) return;
    setState(() => _loadingSlots.add(index));
    ui.Image? snap;
    try {
      snap = await widget.captureCanvasImage();
      if (!mounted) {
        snap?.dispose();
        return;
      }
      if (snap == null) {
        _showNotice('Canvas snapshot is unavailable.');
        return;
      }

      final img = await _shrinkForPreview(snap);
      snap = null;
      if (!mounted) {
        img.dispose();
        return;
      }
      _setSlotImage(index, img);
    } catch (_) {
      snap?.dispose();
      if (mounted) _showNotice('Could not capture the canvas.');
    } finally {
      if (mounted) {
        setState(() => _loadingSlots.remove(index));
      }
    }
  }

  // -------------------------------------------------------------------------
  // Mobile Title Cut Check (LayoutBuilder-independent exact 360px card math)
  // -------------------------------------------------------------------------

  _TitleCutResult _analyzeTitle(BuildContext context, String title) {
    final count = title.runes.length;
    final direction = _directionFor(title);
    if (title.isEmpty) {
      return _TitleCutResult(
        charCount: 0,
        exceeded: false,
        visibleText: '',
        hiddenText: '',
        direction: direction,
      );
    }

    final textScaler = MediaQuery.textScalerOf(context);
    final probe = TextPainter(
      text: TextSpan(text: title, style: _kMobileTitleStyle),
      maxLines: 2,
      textDirection: direction,
      ellipsis: '…',
      textScaler: textScaler,
    )..layout(maxWidth: _kMobileTitleWidth);
    final exceeded = probe.didExceedMaxLines;
    probe.dispose();

    if (!exceeded) {
      return _TitleCutResult(
        charCount: count,
        exceeded: false,
        visibleText: title,
        hiddenText: '',
        direction: direction,
      );
    }

    // Binary-search the longest rune-prefix that fits in two lines.
    // Rune slicing keeps Unicode/Urdu/emoji surrogate pairs intact.
    final runes = title.runes.toList(growable: false);
    var lo = 0;
    var hi = runes.length;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      final candidate = String.fromCharCodes(runes, 0, mid);
      final tp = TextPainter(
        text: TextSpan(text: candidate, style: _kMobileTitleStyle),
        maxLines: 2,
        textDirection: direction,
        textScaler: textScaler,
      )..layout(maxWidth: _kMobileTitleWidth);
      final fits = !tp.didExceedMaxLines;
      tp.dispose();
      if (fits) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }

    final safeCut = lo.clamp(0, runes.length);
    return _TitleCutResult(
      charCount: count,
      exceeded: true,
      visibleText: String.fromCharCodes(runes, 0, safeCut),
      hiddenText: String.fromCharCodes(runes, safeCut, runes.length),
      direction: direction,
    );
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final maxW = math.max(320.0, mq.size.width - 32);
    final maxH = math.max(360.0, mq.size.height - 32);
    final width = math.min(1360.0, maxW);
    final height = math.min(900.0, maxH);

    return Dialog(
      backgroundColor: _kDialogBg,
      insetPadding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: _kDialogBorder),
      ),
      child: SizedBox(
        width: width,
        height: height,
        child: Column(
          children: [
            _buildHeader(),
            _buildControls(),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 900) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 374,
                          child: _buildSlotList(shrinkWrap: false),
                        ),
                        const VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: _kDialogBorder,
                        ),
                        Expanded(child: _buildPreviewArea(innerScroll: true)),
                      ],
                    );
                  }
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                          child: _buildSlotList(shrinkWrap: true),
                        ),
                        const Divider(height: 1, color: _kDialogBorder),
                        _buildPreviewArea(innerScroll: false),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 11, 8, 11),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _kDialogBorder)),
      ),
      child: Row(
        children: [
          const Icon(Icons.phone_iphone_rounded, size: 19, color: _kAccent),
          const SizedBox(width: 8),
          const Text(
            'Packaging Preview',
            style: TextStyle(
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              color: _kDialogText,
            ),
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'YouTube Thumbnail & Title Tester • Safe Zones • Mobile Title Cut Check',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: _kDialogMuted),
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Close',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 18, color: _kDialogMuted),
          ),
        ],
      ),
    );
  }

  Widget _buildControls() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: _kDialogBorder)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _TogglePill(
            label: 'Desktop Feed',
            icon: Icons.grid_view_rounded,
            selected: _desktopFeed,
            onTap: () => setState(() => _desktopFeed = true),
          ),
          _TogglePill(
            label: 'Mobile Feed',
            icon: Icons.smartphone_rounded,
            selected: !_desktopFeed,
            onTap: () => setState(() => _desktopFeed = false),
          ),
          _controlDivider(),
          _TogglePill(
            label: 'Dark',
            icon: Icons.dark_mode_rounded,
            selected: _dark,
            onTap: () => setState(() => _dark = true),
          ),
          _TogglePill(
            label: 'Light',
            icon: Icons.light_mode_rounded,
            selected: !_dark,
            onTap: () => setState(() => _dark = false),
          ),
          _controlDivider(),
          _TogglePill(
            label: 'Squint Test',
            icon: Icons.blur_on_rounded,
            selected: _squint,
            onTap: () => setState(() => _squint = !_squint),
          ),
          _TogglePill(
            label: 'Grayscale',
            icon: Icons.grain_rounded,
            selected: _grayscale,
            onTap: () => setState(() => _grayscale = !_grayscale),
          ),
          _TogglePill(
            label: 'Safe Zone',
            icon: Icons.crop_free_rounded,
            selected: _safeZones,
            onTap: () => setState(() => _safeZones = !_safeZones),
          ),
          _controlDivider(),
          _buildSharedField(
            label: 'Channel',
            controller: _channelController,
            width: 176,
          ),
          _buildSharedField(
            label: 'Views / Time',
            controller: _viewsController,
            width: 258,
          ),
        ],
      ),
    );
  }

  Widget _controlDivider() {
    return Container(
      width: 1,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 2),
      color: _kDialogBorder,
    );
  }

  Widget _buildSharedField({
    required String label,
    required TextEditingController controller,
    required double width,
  }) {
    return Container(
      width: width,
      height: 31,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _kDialogCard,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: _kDialogBorder),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: _kDialogMuted,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 10.8, color: _kDialogText),
              cursorColor: _kAccent,
              decoration: const InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintStyle: TextStyle(fontSize: 10.8, color: _kDialogHint),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSlotList({required bool shrinkWrap}) {
    final children = <Widget>[
      for (var i = 0; i < 4; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _buildSlotEditor(i),
        ),
    ];
    if (shrinkWrap) return Column(children: children);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      children: children,
    );
  }

  Widget _buildSlotEditor(int index) {
    final slot = _slots[index];
    final label = String.fromCharCode(65 + index);
    final loading = _loadingSlots.contains(index);

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _kDialogCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _kDialogBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _slotBadge(label, _kSlotColors[index]),
              const SizedBox(width: 7),
              Text(
                'Slot $label',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: _kDialogText,
                ),
              ),
              const Spacer(),
              if (loading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _kAccent,
                  ),
                )
              else ...[
                _MiniActionButton(
                  icon: Icons.image_outlined,
                  label: 'Load Image',
                  onTap: () => _pickSlotImage(index),
                ),
                const SizedBox(width: 5),
                _MiniActionButton(
                  icon: Icons.crop_original_rounded,
                  label: 'Use Canvas',
                  onTap: () => _useCanvasForSlot(index),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: slot.titleController,
            onChanged: (_) => setState(() {}),
            style: const TextStyle(fontSize: 12, color: _kDialogText),
            cursorColor: _kAccent,
            minLines: 1,
            maxLines: 2,
            decoration: _fieldDecoration('Video title (editable)'),
          ),
          const SizedBox(height: 6),
          _buildTitleCutCheck(slot.titleController.text),
          const SizedBox(height: 7),
          Row(
            children: [
              const Text(
                'Duration',
                style: TextStyle(fontSize: 10.5, color: _kDialogMuted),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 92,
                child: TextField(
                  controller: slot.durationController,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 11.5, color: _kDialogText),
                  cursorColor: _kAccent,
                  textAlign: TextAlign.center,
                  decoration: _fieldDecoration('10:24'),
                ),
              ),
              const Spacer(),
              if (slot.image != null)
                Text(
                  '${slot.image!.width}×${slot.image!.height}',
                  style: const TextStyle(fontSize: 10, color: _kDialogMuted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTitleCutCheck(String title) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cut = _analyzeTitle(context, title);
        final compact = constraints.maxWidth < 300;
        final counter = _charCounter(cut.charCount);
        final chip = _titleCutChip(cut);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact)
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [counter, chip],
              )
            else
              Row(
                children: [
                  counter,
                  const SizedBox(width: 6),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: chip,
                    ),
                  ),
                ],
              ),
            if (cut.exceeded) ...[
              const SizedBox(height: 5),
              _hiddenTailPreview(cut),
            ],
          ],
        );
      },
    );
  }

  Widget _slotBadge(String label, Color color) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withAlpha(46),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withAlpha(170)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    );
  }

  Widget _charCounter(int count) {
    final over60 = count > 60;
    final near = count > 50;
    final color = over60
        ? _kAmber
        : near
            ? const Color(0xFFFFD180)
            : _kDialogMuted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: over60
          ? BoxDecoration(
              color: _kAmber.withAlpha(46),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _kAmber.withAlpha(150)),
            )
          : null,
      child: Text(
        '$count / 60 chars',
        style: TextStyle(
          fontSize: 10,
          fontWeight: over60 ? FontWeight.w700 : FontWeight.w500,
          color: color,
        ),
      ),
    );
  }

  Widget _titleCutChip(_TitleCutResult cut) {
    final Color color;
    final String label;
    final IconData icon;
    if (cut.exceeded) {
      color = _kRedOrange;
      label = 'Cuts off on mobile';
      icon = Icons.error_outline_rounded;
    } else if (cut.nearCut) {
      color = _kAmber;
      label = 'Near mobile cut';
      icon = Icons.warning_amber_rounded;
    } else {
      color = _kGreen;
      label = 'Fits on mobile';
      icon = Icons.check_circle_outline_rounded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(38),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(135)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: color),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9.8,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _hiddenTailPreview(_TitleCutResult cut) {
    final visible = cut.visibleText;
    final hidden = cut.hiddenText;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
      decoration: BoxDecoration(
        color: _kRedOrange.withAlpha(22),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _kAmber.withAlpha(90)),
      ),
      child: Directionality(
        textDirection: cut.direction,
        child: Text.rich(
          TextSpan(
            style: const TextStyle(fontSize: 10, height: 1.25),
            children: [
              if (visible.isNotEmpty)
                TextSpan(
                  text: visible,
                  style: const TextStyle(color: _kDialogText),
                ),
              if (hidden.isNotEmpty) ...[
                TextSpan(
                  text: '…',
                  style: TextStyle(color: _kAmber.withAlpha(230)),
                ),
                TextSpan(
                  text: hidden,
                  style: const TextStyle(
                    color: _kAmber,
                    decoration: TextDecoration.lineThrough,
                    decorationColor: _kAmber,
                    backgroundColor: Color(0x33FFB300),
                  ),
                ),
              ],
            ],
          ),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.start,
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Feed preview
  // -------------------------------------------------------------------------

  Widget _buildPreviewArea({required bool innerScroll}) {
    final Widget body;
    if (_desktopFeed) {
      body = LayoutBuilder(
        builder: (context, constraints) {
          final usable = math.max(1.0, constraints.maxWidth - 32 - 16);
          final cardW = usable / 2;
          final extent = cardW * 9 / 16 + 98;
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
              mainAxisExtent: extent,
            ),
            itemCount: 4,
            itemBuilder: (_, index) => _buildDesktopCard(index),
          );
        },
      );
    } else {
      body = Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final column = SizedBox(
              width: _kMobileFeedWidth,
              child: Column(
                children: [
                  for (var i = 0; i < 4; i++) _buildMobileCard(i),
                ],
              ),
            );
            if (constraints.maxWidth < _kMobileFeedWidth) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: column,
              );
            }
            return Center(child: column);
          },
        ),
      );
    }

    return Container(
      color: _dark ? _kYtDarkBg : _kYtLightBg,
      child: innerScroll ? SingleChildScrollView(child: body) : body,
    );
  }

  Widget _buildDesktopCard(int index) {
    final slot = _slots[index];
    final primary = _dark ? _kYtDarkText : _kYtLightText;
    final secondary = _dark ? _kYtDarkSecondary : _kYtLightSecondary;
    final rawTitle = slot.titleController.text;
    final isEmptyTitle = rawTitle.trim().isEmpty;
    final titleText = isEmptyTitle ? 'Video title preview' : rawTitle;
    final direction = _directionFor(rawTitle);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildThumbnail(index, isDesktopCard: true),
        const SizedBox(height: 10),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _avatar(index),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Directionality(
                      textDirection: direction,
                      child: Text(
                        titleText,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.start,
                        style: _kMobileTitleStyle.copyWith(
                          color: isEmptyTitle ? secondary : primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _channelText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _kCardMetaStyle.copyWith(color: secondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _viewsText(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _kCardMetaStyle.copyWith(color: secondary),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.more_vert_rounded, size: 18, color: secondary),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMobileCard(int index) {
    final slot = _slots[index];
    final primary = _dark ? _kYtDarkText : _kYtLightText;
    final secondary = _dark ? _kYtDarkSecondary : _kYtLightSecondary;
    final rawTitle = slot.titleController.text;
    final isEmptyTitle = rawTitle.trim().isEmpty;
    final titleText = isEmptyTitle ? 'Video title preview' : rawTitle;
    final direction = _directionFor(rawTitle);

    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildThumbnail(index, isDesktopCard: false),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _kMobileCardPad),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _avatar(index),
                const SizedBox(width: _kMobileAvatarGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Directionality(
                        textDirection: direction,
                        child: Text(
                          titleText,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.start,
                          style: _kMobileTitleStyle.copyWith(
                            color: isEmptyTitle ? secondary : primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _channelText(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _kCardMetaStyle.copyWith(color: secondary),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        _viewsText(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _kCardMetaStyle.copyWith(color: secondary),
                      ),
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

  String _channelText() {
    final text = _channelController.text.trim();
    return text.isEmpty ? 'Your Channel' : text;
  }

  String _viewsText() {
    final text = _viewsController.text.trim();
    return text.isEmpty ? '12K views • 2 hours ago' : text;
  }

  Widget _avatar(int index) {
    return Container(
      width: _kMobileAvatarSize,
      height: _kMobileAvatarSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _kSlotColors[index],
        shape: BoxShape.circle,
      ),
      child: Text(
        String.fromCharCode(65 + index),
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Thumbnail + filters + safe zones
  // -------------------------------------------------------------------------

  Widget _buildThumbnail(int index, {required bool isDesktopCard}) {
    final slot = _slots[index];
    final image = slot.image;
    final hasImage = image != null;
    final placeholderBg = _dark ? const Color(0xFF272727) : const Color(0xFFE8E8E8);
    final placeholderFg = _dark ? const Color(0xFF717171) : const Color(0xFF9E9E9E);

    Widget imageContent;
    if (hasImage) {
      imageContent = RawImage(
        image: image,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
      );
    } else {
      imageContent = Container(
        color: placeholderBg,
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_outlined, size: 24, color: placeholderFg),
            const SizedBox(height: 4),
            Text(
              'Slot ${String.fromCharCode(65 + index)}',
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: placeholderFg,
              ),
            ),
          ],
        ),
      );
    }

    Widget filtered = imageContent;
    if (_grayscale) {
      filtered = ColorFiltered(
        colorFilter: _kGrayscaleFilter,
        child: filtered,
      );
    }
    if (_squint) {
      filtered = ImageFiltered(
        imageFilter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
        child: filtered,
      );
    }

    final duration = slot.durationController.text.trim();

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(child: filtered),
            // Guides sit above blur/grayscale so they stay crisp in Squint Test.
            if (_safeZones) _safeZoneOverlay(isDesktopCard: isDesktopCard),
            if (hasImage && duration.isNotEmpty)
              Positioned(
                right: 8,
                bottom: 8,
                child: _durationPill(duration),
              ),
          ],
        ),
      ),
    );
  }

  Widget _durationPill(String duration) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withAlpha(204),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        duration,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w600,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _safeZoneOverlay({required bool isDesktopCard}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        return Stack(
          children: [
            // Bottom-right timestamp danger box: ~24% width × ~18% height.
            Positioned(
              right: 8,
              bottom: 8,
              width: w * 0.24,
              height: h * 0.18,
              child: _guideBox(
                color: const Color(0xFFFF3B30),
                fillAlpha: 62,
                borderAlpha: 230,
                label: 'TIME / SAFE',
              ),
            ),
            // Desktop hover Watch Later / Queue area: ~14% width × ~22% height.
            if (isDesktopCard)
              Positioned(
                right: 8,
                top: 8,
                width: w * 0.14,
                height: h * 0.22,
                child: _guideBox(
                  color: Colors.white,
                  fillAlpha: 34,
                  borderAlpha: 155,
                  icon: Icons.watch_later_outlined,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _guideBox({
    required Color color,
    required int fillAlpha,
    required int borderAlpha,
    String? label,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: color.withAlpha(fillAlpha),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withAlpha(borderAlpha), width: 1.1),
      ),
      child: label != null
          ? Align(
              alignment: Alignment.topLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topLeft,
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 7,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                    color: color.withAlpha(236),
                  ),
                ),
              ),
            )
          : Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Icon(
                  icon ?? Icons.crop_free_rounded,
                  size: 14,
                  color: color.withAlpha(220),
                ),
              ),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Small shared widgets
// ---------------------------------------------------------------------------

class _TogglePill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _TogglePill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? _kAccent : _kDialogMuted;
    return Material(
      color: selected ? _kAccent.withAlpha(38) : _kDialogCard,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: selected ? _kAccent.withAlpha(190) : _kDialogBorder,
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 10.8,
                  fontWeight: FontWeight.w600,
                  color: selected ? _kDialogText : _kDialogMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _MiniActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _kAccent.withAlpha(32),
      borderRadius: BorderRadius.circular(6),
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: _kAccent.withAlpha(110)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: _kAccent),
              const SizedBox(width: 4),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: _kAccent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
