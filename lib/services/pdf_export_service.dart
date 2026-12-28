import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:syncfusion_flutter_pdf/pdf.dart';

class PdfExportRasterLayer {
  final Uint8List pngBytes;

  const PdfExportRasterLayer(this.pngBytes);
}

class PdfExportTextLayer {
  final String text;
  final String? fontPath;
  final double fontSize;
  final double centerX;
  final double centerY;
  final double width;
  final double height;
  final double rotationDeg;
  final double opacity;
  final ui.Color color;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strikeThrough;
  final ui.TextAlign alignment;
  final String textCase;
  final bool isRtl;

  const PdfExportTextLayer({
    required this.text,
    required this.fontPath,
    required this.fontSize,
    required this.centerX,
    required this.centerY,
    required this.width,
    required this.height,
    required this.rotationDeg,
    required this.opacity,
    required this.color,
    required this.bold,
    required this.italic,
    required this.underline,
    required this.strikeThrough,
    required this.alignment,
    required this.textCase,
    required this.isRtl,
  });
}

class PdfExportPage {
  final int width;
  final int height;
  final List<Object> layers;

  const PdfExportPage({
    required this.width,
    required this.height,
    required this.layers,
  });
}

class PdfExportService {
  static Future<Uint8List> buildDocument(
    List<PdfExportPage> pages,
  ) async {
    if (pages.isEmpty) throw ArgumentError('At least one PDF page is required.');
    final document = PdfDocument();
    try {
      for (final pageData in pages) {
        final section = document.sections!.add();
        final settings = PdfPageSettings()
          ..size = ui.Size(pageData.width.toDouble(), pageData.height.toDouble());
        settings.setMargins(0);
        section.pageSettings = settings;
        final page = section.pages.add();
        for (final layer in pageData.layers) {
          if (layer is PdfExportRasterLayer) {
            page.graphics.drawImage(
              PdfBitmap(layer.pngBytes),
              ui.Rect.fromLTWH(
                0,
                0,
                pageData.width.toDouble(),
                pageData.height.toDouble(),
              ),
            );
          } else if (layer is PdfExportTextLayer) {
            _drawText(page.graphics, layer);
          } else {
            throw ArgumentError.value(layer, 'layers', 'Unsupported PDF layer.');
          }
        }
      }
      return Uint8List.fromList(await document.save());
    } finally {
      document.dispose();
    }
  }

  static void _drawText(PdfGraphics graphics, PdfExportTextLayer layer) {
    if (layer.text.isEmpty || layer.opacity <= 0 || layer.fontSize <= 0) return;
    final styles = <PdfFontStyle>[
      if (layer.bold) PdfFontStyle.bold,
      if (layer.italic) PdfFontStyle.italic,
      if (layer.underline) PdfFontStyle.underline,
      if (layer.strikeThrough) PdfFontStyle.strikethrough,
    ];
    final size = layer.fontSize;
    PdfFont font;
    final fontFile = layer.fontPath;
    if (fontFile != null && File(fontFile).existsSync()) {
      try {
        font = PdfTrueTypeFont(
          File(fontFile).readAsBytesSync(),
          size,
          multiStyle: styles.isEmpty ? null : styles,
        );
      } catch (_) {
        font = PdfStandardFont(
          PdfFontFamily.helvetica,
          size,
          multiStyle: styles.isEmpty ? null : styles,
        );
      }
    } else {
      font = PdfStandardFont(
        PdfFontFamily.helvetica,
        size,
        multiStyle: styles.isEmpty ? null : styles,
      );
    }

    final align = switch (layer.alignment) {
      ui.TextAlign.center => PdfTextAlignment.center,
      ui.TextAlign.right || ui.TextAlign.end => PdfTextAlignment.right,
      ui.TextAlign.justify => PdfTextAlignment.justify,
      _ => PdfTextAlignment.left,
    };
    final brush = PdfSolidBrush(
      PdfColor(
        layer.color.red,
        layer.color.green,
        layer.color.blue,
        (layer.color.alpha * layer.opacity).round().clamp(0, 255).toInt(),
      ),
    );
    final state = graphics.save();
    try {
      graphics
        ..translateTransform(layer.centerX, layer.centerY)
        ..rotateTransform(layer.rotationDeg)
        ..drawString(
          _applyTextCase(layer.text, layer.textCase),
          font,
          brush: brush,
          format: PdfStringFormat(
            alignment: align,
            textDirection: layer.isRtl
                ? PdfTextDirection.rightToLeft
                : PdfTextDirection.leftToRight,
          ),
          bounds: ui.Rect.fromLTWH(
            -layer.width / 2,
            -layer.height / 2,
            layer.width,
            layer.height,
          ),
        );
    } finally {
      graphics.restore(state);
    }

    static String _applyTextCase(String text, String mode) {
      switch (mode) {
        case 'upper':
        case 'small_caps':
          return text.toUpperCase();
        case 'lower':
          return text.toLowerCase();
        case 'title':
          return text.splitMapJoin(
            RegExp(r'\S+'),
            onMatch: (match) {
              final word = match.group(0)!;
              return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
            },
          );
        default:
          return text;
      }
    }
  }
}
