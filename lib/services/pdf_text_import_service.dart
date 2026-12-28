import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:syncfusion_flutter_pdf/pdf.dart';

class PdfEditableTextLine {
  final String text;
  final ui.Rect bounds;
  final double fontSize;
  final String fontName;
  final bool isBold;
  final bool isItalic;

  const PdfEditableTextLine({
    required this.text,
    required this.bounds,
    required this.fontSize,
    required this.fontName,
    required this.isBold,
    required this.isItalic,
  });
}

class PdfPageTextContent {
  final int pageIndex;
  final ui.Size pageSize;
  final List<PdfEditableTextLine> lines;

  const PdfPageTextContent({
    required this.pageIndex,
    required this.pageSize,
    required this.lines,
  });
}

class PdfTextImportService {
  static Future<Map<int, PdfPageTextContent>> extractPages({
    required String pdfPath,
    required List<int> pageIndices,
  }) async {
    final document = PdfDocument(inputBytes: await File(pdfPath).readAsBytes());
    try {
      final extractor = PdfTextExtractor(document);
      final result = <int, PdfPageTextContent>{};
      for (final pageIndex in pageIndices.toSet()) {
        if (pageIndex < 0 || pageIndex >= document.pages.count) continue;
        final page = document.pages[pageIndex];
        final lines = extractor
            .extractTextLines(
              startPageIndex: pageIndex,
              endPageIndex: pageIndex,
            )
            .where((line) =>
                line.pageIndex == pageIndex && line.text.trim().isNotEmpty)
            .map(
              (line) => PdfEditableTextLine(
                text: line.text,
                bounds: line.bounds,
                fontSize: line.fontSize,
                fontName: line.fontName,
                isBold: line.fontStyle.contains(PdfFontStyle.bold),
                isItalic: line.fontStyle.contains(PdfFontStyle.italic),
              ),
            )
            .toList();
        result[pageIndex] = PdfPageTextContent(
          pageIndex: pageIndex,
          pageSize: page.size,
          lines: lines,
        );
      }
      return result;
    } finally {
      document.dispose();
    }
  }

  static Future<Uint8List> maskTextFromRaster({
    required Uint8List pngBytes,
    required int width,
    required int height,
    required List<ui.Rect> textBounds,
  }) async {
    if (textBounds.isEmpty) return pngBytes;
    final codec = await ui.instantiateImageCodec(pngBytes);
    final frame = await codec.getNextFrame();
    codec.dispose();
    final image = frame.image;
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) return pngBytes;
      final pixels = data.buffer.asUint8List();
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(
        recorder,
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      );
      canvas.drawImageRect(
        image,
        ui.Rect.fromLTWH(
          0,
          0,
          image.width.toDouble(),
          image.height.toDouble(),
        ),
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.high,
      );
      for (final bounds in textBounds) {
        final rect = bounds
            .inflate(1.5)
            .intersect(ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()));
        if (rect.isEmpty) continue;
        final color = _sampleSurroundingColor(
          pixels,
          image.width,
          image.height,
          rect,
        );
        canvas.drawRect(rect, ui.Paint()..color = color);
      }
      final picture = recorder.endRecording();
      final masked = await picture.toImage(width, height);
      picture.dispose();
      try {
        final output = await masked.toByteData(format: ui.ImageByteFormat.png);
        if (output == null) return pngBytes;
        return output.buffer.asUint8List();
      } finally {
        masked.dispose();
      }
    } finally {
      image.dispose();
    }
  }

  static ui.Color _sampleSurroundingColor(
    Uint8List pixels,
    int width,
    int height,
    ui.Rect rect,
  ) {
    final left = rect.left.floor();
    final top = rect.top.floor();
    final right = rect.right.ceil();
    final bottom = rect.bottom.ceil();
    var red = 0;
    var green = 0;
    var blue = 0;
    var alpha = 0;
    var count = 0;

    void sample(int x, int y) {
      if (x < 0 || y < 0 || x >= width || y >= height) return;
      final offset = (y * width + x) * 4;
      if (pixels[offset + 3] < 200) return;
      red += pixels[offset];
      green += pixels[offset + 1];
      blue += pixels[offset + 2];
      alpha += pixels[offset + 3];
      count++;
    }

    for (var x = left - 3; x <= right + 3; x++) {
      for (var pad = 1; pad <= 3; pad++) {
        sample(x, top - pad);
        sample(x, bottom + pad);
      }
    }
    for (var y = top; y <= bottom; y++) {
      for (var pad = 1; pad <= 3; pad++) {
        sample(left - pad, y);
        sample(right + pad, y);
      }
    }
    if (count == 0) return const ui.Color(0xFFFFFFFF);
    return ui.Color.fromARGB(
      (alpha / count).round().clamp(0, 255).toInt(),
      (red / count).round().clamp(0, 255).toInt(),
      (green / count).round().clamp(0, 255).toInt(),
      (blue / count).round().clamp(0, 255).toInt(),
    );
  }

  static List<ui.Rect> scaleBoundsToRaster({
    required PdfPageTextContent content,
    required int rasterWidth,
    required int rasterHeight,
  }) {
    final scaleX = rasterWidth / math.max(1.0, content.pageSize.width);
    final scaleY = rasterHeight / math.max(1.0, content.pageSize.height);
    return content.lines
        .map(
          (line) => ui.Rect.fromLTWH(
            line.bounds.left * scaleX,
            line.bounds.top * scaleY,
            line.bounds.width * scaleX,
            line.bounds.height * scaleY,
          ).intersect(
            ui.Rect.fromLTWH(
              0,
              0,
              rasterWidth.toDouble(),
              rasterHeight.toDouble(),
            ),
          ),
        )
        .where((rect) => !rect.isEmpty)
        .toList();
  }
}
