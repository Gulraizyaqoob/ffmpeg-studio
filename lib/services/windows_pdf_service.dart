import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;

/// Dimensions of a single PDF page in 96-DPI logical DIPs (as reported by WinRT PdfPage.Size).
class PdfPageDimensions {
  final int zeroBasedIndex;
  final double widthDip;
  final double heightDip;

  const PdfPageDimensions({
    required this.zeroBasedIndex,
    required this.widthDip,
    required this.heightDip,
  });

  int pixelWidthAtDpi(int dpi) =>
      math.max(1, (widthDip * (dpi / 96.0)).round());

  int pixelHeightAtDpi(int dpi) =>
      math.max(1, (heightDip * (dpi / 96.0)).round());
}

/// Metadata probe result returned before importing a PDF document.
class PdfDocumentProbe {
  final String pdfPath;
  final String fileName;
  final int pageCount;
  final List<PdfPageDimensions> pages;

  const PdfDocumentProbe({
    required this.pdfPath,
    required this.fileName,
    required this.pageCount,
    required this.pages,
  });
}

/// One rendered PNG page produced by [WindowsPdfService].
class RenderedPdfPage {
  final int zeroBasedIndex;
  final int pageNumber; // 1-based
  final String pngPath;
  final int width;
  final int height;

  const RenderedPdfPage({
    required this.zeroBasedIndex,
    required this.pageNumber,
    required this.pngPath,
    required this.width,
    required this.height,
  });
}

/// Native Windows WinRT PDF Rasterizer + Pure-Dart Multi-Page PDF 1.4 Writer.
///
/// Uses Windows 10/11 built-in `Windows.Data.Pdf.PdfDocument` via `FileStream` +
/// `AsRandomAccessStream` (works on any path/drive with zero external C++ binaries
/// and zero raw PDF JPEG stream scraping). Every page is rasterized with real
/// fonts, vectors, and images onto an explicit opaque pure white background.
class WindowsPdfService {
  static const List<int> supportedDpis = [150, 200, 300];

  // Shared WinRT PowerShell helper preamble (uses FileStream -> AsRandomAccessStream
  // to avoid WinRT StorageFile broker path issues across drives & Unicode folders).
  static const String _winRtPreamble = r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$asTaskGeneric = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
})[0]
$asTaskAction = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
    $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncAction'
})[0]
function AwaitOp($WinRtTask, $ResultType) {
    $netTask = $asTaskGeneric.MakeGenericMethod($ResultType).Invoke($null, @($WinRtTask))
    return $netTask.GetAwaiter().GetResult()
}
function AwaitAct($WinRtTask) {
    $netTask = $asTaskAction.Invoke($null, @($WinRtTask))
    $null = $netTask.GetAwaiter().GetResult()
}
[void][Windows.Data.Pdf.PdfDocument, Windows.Data.Pdf, ContentType=WindowsRuntime]
[void][Windows.Data.Pdf.PdfPageRenderOptions, Windows.Data.Pdf, ContentType=WindowsRuntime]
[void][Windows.UI.Colors, Windows.UI, ContentType=WindowsRuntime]
[void][Windows.Graphics.Imaging.BitmapEncoder, Windows.Graphics.Imaging, ContentType=WindowsRuntime]
''';

  /// Parses a user page range expression such as `"1-5, 8, 12-15"` into sorted,
  /// deduplicated 0-based page indices within `[0, totalPages - 1]`.
  static List<int> parsePageRange(String input, int totalPages) {
    if (totalPages <= 0) return const [];
    final trimmed = input.trim();
    if (trimmed.isEmpty) return const [];

    final chosen = <int>{};
    final parts = trimmed.split(RegExp(r'[,;\s]+'));
    for (final raw in parts) {
      final token = raw.trim();
      if (token.isEmpty) continue;
      if (token.contains('-')) {
        final bounds = token.split('-');
        if (bounds.length != 2) continue;
        final a = int.tryParse(bounds[0].trim());
        final b = int.tryParse(bounds[1].trim());
        if (a == null || b == null) continue;
        final start = math.min(a, b).clamp(1, totalPages).toInt();
        final end = math.max(a, b).clamp(1, totalPages).toInt();
        for (int pNum = start; pNum <= end; pNum++) {
          chosen.add(pNum - 1);
        }
      } else {
        final single = int.tryParse(token);
        if (single != null && single >= 1 && single <= totalPages) {
          chosen.add(single - 1);
        }
      }
    }
    final sorted = chosen.toList()..sort();
    return sorted;
  }

  /// Validates that [pngPath] exists, has a real PNG magic header, and is non-empty.
  static Future<bool> isValidRenderedPng(String pngPath) async {
    try {
      final f = File(pngPath);
      if (!f.existsSync()) return false;
      final len = await f.length();
      if (len < 1200) return false;
      final raf = await f.open();
      try {
        final header = await raf.read(8);
        if (header.length < 8) return false;
        // PNG signature: 89 50 4E 47 0D 0A 1A 0A
        return header[0] == 0x89 &&
            header[1] == 0x50 &&
            header[2] == 0x4E &&
            header[3] == 0x47 &&
            header[4] == 0x0D &&
            header[5] == 0x0A &&
            header[6] == 0x1A &&
            header[7] == 0x0A;
      } finally {
        await raf.close();
      }
    } catch (_) {
      return false;
    }
  }

  /// Probes total page count and per-page dimensions using native Windows WinRT PdfDocument.
  static Future<PdfDocumentProbe> probePdf(String pdfPath) async {
    if (!File(pdfPath).existsSync()) {
      throw Exception('PDF file not found: $pdfPath');
    }

    final tmpDir = await Directory.systemTemp.createTemp('fsp_pdf_probe_');
    final scriptFile = File(p.join(tmpDir.path, 'probe_pdf.ps1'));
    const probeBody = '''
param([string]\$PdfPath)
$_winRtPreamble
\$fs = [System.IO.File]::OpenRead(\$PdfPath)
try {
    \$ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream(\$fs)
    \$pdf = AwaitOp ([Windows.Data.Pdf.PdfDocument]::LoadFromStreamAsync(\$ras)) ([Windows.Data.Pdf.PdfDocument])
    \$count = [int]\$pdf.PageCount
    Write-Output "PDF_COUNT|\$count"
    for (\$i = 0; \$i -lt \$count; \$i++) {
        \$pg = \$pdf.GetPage([uint32]\$i)
        \$w = [Math]::Round(\$pg.Size.Width, 2)
        \$h = [Math]::Round(\$pg.Size.Height, 2)
        \$pg.Dispose()
        Write-Output "PDF_PAGE|\$i|\$w|\$h"
    }
} finally {
    \$fs.Dispose()
}
''';

    try {
      await scriptFile.writeAsString(probeBody, encoding: utf8);
      final res = await Process.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptFile.path,
          '-PdfPath',
          pdfPath,
        ],
      ).timeout(const Duration(seconds: 30));

      if (res.exitCode != 0) {
        final err = '${res.stderr}'.trim();
        throw Exception(
          err.isNotEmpty
              ? 'Windows PDF reader failed: $err'
              : 'Could not open PDF document (exit ${res.exitCode}).',
        );
      }

      int count = 0;
      final pages = <PdfPageDimensions>[];
      final lines = '${res.stdout}'.split(RegExp(r'\r?\n'));
      for (final raw in lines) {
        final line = raw.trim();
        if (line.startsWith('PDF_COUNT|')) {
          count = int.tryParse(line.substring(10).trim()) ?? 0;
        } else if (line.startsWith('PDF_PAGE|')) {
          final parts = line.split('|');
          if (parts.length >= 4) {
            final idx = int.tryParse(parts[1]) ?? pages.length;
            final wDip = double.tryParse(parts[2]) ?? 794.0;
            final hDip = double.tryParse(parts[3]) ?? 1123.0;
            pages.add(PdfPageDimensions(
              zeroBasedIndex: idx,
              widthDip: math.max(10.0, wDip),
              heightDip: math.max(10.0, hDip),
            ));
          }
        }
      }

      if (count <= 0) {
        throw Exception('PDF document contains no readable pages (or is password-protected).');
      }

      return PdfDocumentProbe(
        pdfPath: pdfPath,
        fileName: p.basename(pdfPath),
        pageCount: count,
        pages: pages,
      );
    } finally {
      try {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// Renders the requested 0-based page indices of [pdfPath] into crisp uncompressed PNGs
  /// on an explicit opaque pure white background at [dpi] (default 200 DPI).
  static Future<List<RenderedPdfPage>> renderPages({
    required String pdfPath,
    required List<int> zeroBasedPages,
    int dpi = 200,
    String? outputDir,
    void Function(int doneCount, int totalCount, int pageNumber)? onProgress,
  }) async {
    if (!File(pdfPath).existsSync()) {
      throw Exception('PDF file not found: $pdfPath');
    }
    if (zeroBasedPages.isEmpty) return const [];

    final safeDpi = dpi.clamp(36, 400).toInt();
    final targetDir = outputDir != null
        ? await Directory(outputDir).create(recursive: true)
        : await Directory(
            p.join(
              Directory.systemTemp.path,
              'fsp_pdf_pages_${DateTime.now().microsecondsSinceEpoch}',
            ),
          ).create(recursive: true);

    final scriptFile = File(p.join(targetDir.path, '_render_pdf.ps1'));
    final pageListCsv = zeroBasedPages.join(',');

    const renderBody = '''
param(
    [string]\$PdfPath,
    [string]\$OutDir,
    [string]\$PageIndicesCsv,
    [double]\$Dpi
)
$_winRtPreamble
\$scale = \$Dpi / 96.0
\$fs = [System.IO.File]::OpenRead(\$PdfPath)
try {
    \$ras = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream(\$fs)
    \$pdf = AwaitOp ([Windows.Data.Pdf.PdfDocument]::LoadFromStreamAsync(\$ras)) ([Windows.Data.Pdf.PdfDocument])
    \$totalInDoc = [int]\$pdf.PageCount
    \$indices = \$PageIndicesCsv.Split(',') | Where-Object { \$_.Trim() -ne '' } | ForEach-Object { [int]\$_.Trim() }
    foreach (\$idx in \$indices) {
        if (\$idx -lt 0 -or \$idx -ge \$totalInDoc) { continue }
        \$page = \$pdf.GetPage([uint32]\$idx)
        try {
            \$w = [uint32][Math]::Max(1, [Math]::Round(\$page.Size.Width * \$scale))
            \$h = [uint32][Math]::Max(1, [Math]::Round(\$page.Size.Height * \$scale))
            # Cap extreme single-page dimensions safely to 4096px preserving exact aspect ratio
            \$maxSide = [Math]::Max([double]\$w, [double]\$h)
            if (\$maxSide -gt 4096.0) {
                \$k = 4096.0 / \$maxSide
                \$w = [uint32][Math]::Max(1, [Math]::Round(\$w * \$k))
                \$h = [uint32][Math]::Max(1, [Math]::Round(\$h * \$k))
            }
            \$opts = New-Object Windows.Data.Pdf.PdfPageRenderOptions
            \$opts.BackgroundColor = [Windows.UI.Colors]::White
            \$opts.DestinationWidth = \$w
            \$opts.DestinationHeight = \$h
            \$opts.BitmapEncoderId = [Windows.Graphics.Imaging.BitmapEncoder]::PngEncoderId

            \$pageNum = \$idx + 1
            \$pad = \$pageNum.ToString().PadLeft(4, '0')
            \$outPng = Join-Path \$OutDir "pdf_page_\${pad}.png"
            \$outFs = [System.IO.File]::Open(\$outPng, [System.IO.FileMode]::Create, [System.IO.FileAccess]::ReadWrite)
            try {
                \$outRas = [System.IO.WindowsRuntimeStreamExtensions]::AsRandomAccessStream(\$outFs)
                AwaitAct (\$page.RenderToStreamAsync(\$outRas, \$opts))
                \$outRas.Dispose()
            } finally {
                \$outFs.Dispose()
            }
            Write-Output "PAGE_OK|\$idx|\$w|\$h|\$outPng"
        } finally {
            \$page.Dispose()
        }
    }
} finally {
    \$fs.Dispose()
}
''';

    await scriptFile.writeAsString(renderBody, encoding: utf8);

    final rendered = <RenderedPdfPage>[];
    final errBuf = StringBuffer();
    int doneCount = 0;
    final total = zeroBasedPages.length;

    try {
      final proc = await Process.start(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-ExecutionPolicy',
          'Bypass',
          '-File',
          scriptFile.path,
          '-PdfPath',
          pdfPath,
          '-OutDir',
          targetDir.path,
          '-PageIndicesCsv',
          pageListCsv,
          '-Dpi',
          '$safeDpi',
        ],
      );

      final outSub = proc.stdout
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen((line) {
        final t = line.trim();
        if (t.startsWith('PAGE_OK|')) {
          final parts = t.split('|');
          if (parts.length >= 5) {
            final idx = int.tryParse(parts[1]) ?? 0;
            final w = int.tryParse(parts[2]) ?? 1200;
            final h = int.tryParse(parts[3]) ?? 1600;
            final pngPath = parts.sublist(4).join('|').trim();
            rendered.add(RenderedPdfPage(
              zeroBasedIndex: idx,
              pageNumber: idx + 1,
              pngPath: pngPath,
              width: w,
              height: h,
            ));
            doneCount++;
            onProgress?.call(doneCount, total, idx + 1);
          }
        }
      });

      final errSub = proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .listen(errBuf.write);

      final exitCode = await proc.exitCode;
      await outSub.cancel();
      await errSub.cancel();

      // Validate every rendered PNG before returning
      final validated = <RenderedPdfPage>[];
      for (final pg in rendered) {
        if (await isValidRenderedPng(pg.pngPath)) {
          validated.add(pg);
        }
      }

      if (validated.isNotEmpty) {
        validated.sort((a, b) => a.zeroBasedIndex.compareTo(b.zeroBasedIndex));
        return validated;
      }

      // Secondary fallback: try pdftoppm if installed (never naive JPEG byte scraping!)
      final popplerPages = await _tryRenderViaPdftoppm(
        pdfPath: pdfPath,
        zeroBasedPages: zeroBasedPages,
        dpi: safeDpi,
        outDir: targetDir.path,
      );
      if (popplerPages.isNotEmpty) {
        return popplerPages;
      }

      final errText = errBuf.toString().trim();
      throw Exception(
        errText.isNotEmpty
            ? 'PDF rasterization failed (exit $exitCode): $errText'
            : 'PDF rasterization produced no valid PNG pages (exit $exitCode).',
      );
    } finally {
      try {
        if (scriptFile.existsSync()) scriptFile.deleteSync();
      } catch (_) {}
    }
  }

  /// Fast thumbnail batch renderer for the lazy-loading Import PDF Dialog.
  static Future<Map<int, String>> renderThumbnailBatch({
    required String pdfPath,
    required List<int> zeroBasedPages,
    int thumbDpi = 42,
    required String cacheDir,
  }) async {
    if (zeroBasedPages.isEmpty) return const {};
    final results = await renderPages(
      pdfPath: pdfPath,
      zeroBasedPages: zeroBasedPages,
      dpi: thumbDpi,
      outputDir: cacheDir,
    );
    return {
      for (final r in results) r.zeroBasedIndex: r.pngPath,
    };
  }

  static Future<List<RenderedPdfPage>> _tryRenderViaPdftoppm({
    required String pdfPath,
    required List<int> zeroBasedPages,
    required int dpi,
    required String outDir,
  }) async {
    final out = <RenderedPdfPage>[];
    for (final idx in zeroBasedPages) {
      final pageNum = idx + 1;
      final prefix = p.join(outDir, 'poppler_p$pageNum');
      try {
        final res = await Process.run(
          'pdftoppm',
          ['-png', '-r', '$dpi', '-f', '$pageNum', '-l', '$pageNum', pdfPath, prefix],
        );
        if (res.exitCode == 0) {
          final dir = Directory(outDir);
          final base = p.basename(prefix);
          final hits = dir
              .listSync()
              .whereType<File>()
              .where((f) =>
                  p.basename(f.path).startsWith(base) &&
                  f.path.toLowerCase().endsWith('.png'))
              .toList();
          if (hits.isNotEmpty && await isValidRenderedPng(hits.first.path)) {
            out.add(RenderedPdfPage(
              zeroBasedIndex: idx,
              pageNumber: pageNum,
              pngPath: hits.first.path,
              width: 0,
              height: 0,
            ));
          }
        }
      } catch (_) {
        break; // pdftoppm not installed
      }
    }
    return out;
  }

  /// Builds a valid, standards-compliant Multi-Page PDF 1.4 document embedding
  /// 1..N JPEG-encoded pages in exact order, preserving each page's aspect ratio!
  static Uint8List buildMultiPagePdfFromJpegs(
    List<({Uint8List jpegBytes, int width, int height})> pages,
  ) {
    if (pages.isEmpty) {
      throw Exception('Cannot build PDF with zero pages.');
    }

    final bb = BytesBuilder();
    final offsets = <int>[0]; // obj 0 placeholder

    void writeStr(String s) => bb.add(latin1.encode(s));

    writeStr('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');

    // Object layout:
    // 1 = Catalog
    // 2 = Pages root
    // For page index i (0..N-1):
    //   pageObjId    = 3 + i * 3
    //   imageObjId   = 4 + i * 3
    //   contentObjId = 5 + i * 3
    final kidsRefs = <String>[
      for (int i = 0; i < pages.length; i++) '${3 + i * 3} 0 R',
    ];

    // 1: Catalog
    offsets.add(bb.length);
    writeStr('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    // 2: Pages
    offsets.add(bb.length);
    writeStr(
      '2 0 obj\n<< /Type /Pages /Kids [${kidsRefs.join(' ')}] /Count ${pages.length} >>\nendobj\n',
    );

    for (int i = 0; i < pages.length; i++) {
      final pg = pages[i];
      final pageObjId = 3 + i * 3;
      final imgObjId = 4 + i * 3;
      final contentObjId = 5 + i * 3;

      // Scale pixel dimensions proportionally into standard 72-DPI PDF points
      double ptW = math.max(1.0, pg.width * 0.75);
      double ptH = math.max(1.0, pg.height * 0.75);
      final maxSide = math.max(ptW, ptH);
      if (maxSide > 1684.0) {
        // Keep A4/Letter prints within comfortable standard PDF page points (~A4 = 595x842)
        final k = 842.0 / maxSide;
        ptW *= k;
        ptH *= k;
      } else if (maxSide < 72.0) {
        final k = 72.0 / maxSide;
        ptW *= k;
        ptH *= k;
      }

      // Page Object
      offsets.add(bb.length);
      writeStr(
        '$pageObjId 0 obj\n'
        '<< /Type /Page /Parent 2 0 R '
        '/MediaBox [0 0 ${ptW.toStringAsFixed(2)} ${ptH.toStringAsFixed(2)}] '
        '/Resources << /XObject << /Im0 $imgObjId 0 R >> >> '
        '/Contents $contentObjId 0 R >>\n'
        'endobj\n',
      );

      // Image XObject (DCTDecode = native JPEG)
      offsets.add(bb.length);
      writeStr(
        '$imgObjId 0 obj\n'
        '<< /Type /XObject /Subtype /Image /Width ${pg.width} /Height ${pg.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode '
        '/Length ${pg.jpegBytes.length} >>\nstream\n',
      );
      bb.add(pg.jpegBytes);
      writeStr('\nendstream\nendobj\n');

      // Page Content Stream
      final content =
          'q\n${ptW.toStringAsFixed(2)} 0 0 ${ptH.toStringAsFixed(2)} 0 0 cm\n/Im0 Do\nQ\n';
      offsets.add(bb.length);
      writeStr(
        '$contentObjId 0 obj\n<< /Length ${content.length} >>\nstream\n'
        '$content\nendstream\nendobj\n',
      );
    }

    // XRef Table
    final xrefOffset = bb.length;
    writeStr('xref\n0 ${offsets.length}\n');
    writeStr('0000000000 65535 f \n');
    for (int i = 1; i < offsets.length; i++) {
      writeStr('${offsets[i].toString().padLeft(10, '0')} 00000 n \n');
    }
    writeStr(
      'trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
      'startxref\n$xrefOffset\n%%EOF\n',
    );
    return bb.toBytes();
  }
}
