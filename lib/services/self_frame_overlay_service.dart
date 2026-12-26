import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

class SelfFrameOverlayPreset {
  final String id;
  final String name;
  final String description;
  final double widthRatio; // Card width as fraction of video width (0.22..0.48)
  final int cornerRadiusPx;
  final String borderColorHex;
  final int borderPx;
  final String anchor; // 'top_right' | 'top_left' | 'bottom_right' | 'center_right'

  const SelfFrameOverlayPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.widthRatio,
    required this.cornerRadiusPx,
    required this.borderColorHex,
    required this.borderPx,
    required this.anchor,
  });
}

class SelfFrameOverlayMoment {
  final double extractFromSec; // Key moment inside source video to snapshot
  final double showAtSec; // Timeline time when the rounded card appears
  final double durationSec; // How long the card stays on screen

  const SelfFrameOverlayMoment({
    required this.extractFromSec,
    required this.showAtSec,
    this.durationSec = 3.2,
  });
}

/// Self-Frame Overlay Generator:
/// Extracts crisp frames directly from key moments of the source video itself
/// and composites them into stylized rounded overlay cards / picture-in-picture
/// animations — zero external image scraping costs!
class SelfFrameOverlayService {
  static Process? _activeProc;
  static bool _cancelRequested = false;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
  }

  static const List<SelfFrameOverlayPreset> presets = [
    SelfFrameOverlayPreset(
      id: 'rounded_pip_top_right',
      name: 'Rounded PIP Card (Top-Right)',
      description: 'Sleek rounded callout frame sliding in top-right with crisp border',
      widthRatio: 0.34,
      cornerRadiusPx: 26,
      borderColorHex: '0x22D3EE',
      borderPx: 4,
      anchor: 'top_right',
    ),
    SelfFrameOverlayPreset(
      id: 'rounded_pip_top_left',
      name: 'Rounded PIP Card (Top-Left)',
      description: 'Editorial top-left key-moment preview card with smooth slide',
      widthRatio: 0.34,
      cornerRadiusPx: 26,
      borderColorHex: '0xFACC15',
      borderPx: 4,
      anchor: 'top_left',
    ),
    SelfFrameOverlayPreset(
      id: 'floating_showcase',
      name: 'Floating Showcase Card',
      description: 'Larger rounded center-right highlight card with clean white frame',
      widthRatio: 0.42,
      cornerRadiusPx: 32,
      borderColorHex: '0xFFFFFF',
      borderPx: 5,
      anchor: 'center_right',
    ),
    SelfFrameOverlayPreset(
      id: 'recap_bottom_right',
      name: 'Recap Callout (Bottom-Right)',
      description: 'Compact lower-third self-frame reminder card',
      widthRatio: 0.30,
      cornerRadiusPx: 22,
      borderColorHex: '0xA855F7',
      borderPx: 4,
      anchor: 'bottom_right',
    ),
  ];

  static SelfFrameOverlayPreset presetById(String id) => presets.firstWhere(
        (e) => e.id == id,
        orElse: () => presets.first,
      );

  static Future<Directory> _overlayOutputDir() async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'ffmpeg_studio_self_overlays'))
        .create(recursive: true);
  }

  static Future<({int width, int height, double durationSec})> _probeVideoInfo(
    String inputPath,
  ) async {
    int w = 1920;
    int h = 1080;
    double dur = 10.0;
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', inputPath]);
      final err = res.stderr.toString();
      final dm = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)').firstMatch(err);
      if (dm != null) {
        dur = (double.parse(dm.group(1)!) * 3600) +
            (double.parse(dm.group(2)!) * 60) +
            double.parse(dm.group(3)!);
      }
      final rm = RegExp(r'Video:.*?(\d{3,4})x(\d{3,4})').firstMatch(err);
      if (rm != null) {
        w = int.tryParse(rm.group(1)!) ?? 1920;
        h = int.tryParse(rm.group(2)!) ?? 1080;
      }
    } catch (_) {}
    return (width: w, height: h, durationSec: dur);
  }

  /// Generates a standalone transparent RGBA PNG rounded overlay card extracted
  /// from [extractAtSec] of [videoPath]. Ideal for dropping directly onto V2!
  static Future<String> generateRoundedCardPng({
    required String videoPath,
    required double extractAtSec,
    String presetId = 'rounded_pip_top_right',
    int cardWidthPx = 640,
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final pr = presetById(presetId);
    final dir = await _overlayOutputDir();
    final safeW = ((cardWidthPx.clamp(240, 1280).toInt()) ~/ 2) * 2;
    final r = pr.cornerRadiusPx.clamp(8, 64).toInt();
    final b = pr.borderPx.clamp(0, 14).toInt();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final base = p.basenameWithoutExtension(videoPath);
    final outPath = p.join(
      dir.path,
      '${base}_card_${extractAtSec.toStringAsFixed(1).replaceAll(".", "_")}s_$stamp.png',
    );

    onProgress?.call(
      'Extracting rounded self-frame card at ${extractAtSec.toStringAsFixed(2)}s...',
      0.30,
    );

    // Build crisp rounded-corner RGBA card with border padding using FFmpeg geq
    final innerW = math.max(120, safeW - b * 2);
    final alphaExpr =
        "if(gt(abs(W/2-X),W/2-$r)*gt(abs(H/2-Y),H/2-$r),if(lte(hypot($r-(W/2-abs(W/2-X)),$r-(H/2-abs(H/2-Y))),$r),255,0),255)";
    final vf =
        "scale=$innerW:-2:flags=lanczos,"
        "pad=iw+${b * 2}:ih+${b * 2}:$b:$b:color=${pr.borderColorHex},"
        "format=rgba,"
        "geq=r='r(X,Y)':g='g(X,Y)':b='b(X,Y)':a='$alphaExpr'";

    await _runFfmpeg([
      '-y',
      '-ss',
      math.max<double>(0.0, extractAtSec).toStringAsFixed(3),
      '-i',
      videoPath,
      '-frames:v',
      '1',
      '-vf',
      vf,
      '-vcodec',
      'png',
      outPath,
    ]);

    if (!File(outPath).existsSync()) {
      throw Exception('Failed to generate rounded self-frame card PNG.');
    }
    onProgress?.call('Rounded card ready: ${p.basename(outPath)}', 1.0);
    return outPath;
  }

  /// Auto-picks evenly spaced key moments from [videoPath] and composites
  /// animated rounded Picture-in-Picture cards onto the video via FFmpeg.
  static Future<String> renderSelfFramePipVideo({
    required String videoPath,
    List<SelfFrameOverlayMoment>? moments,
    int autoCardCount = 3,
    String presetId = 'rounded_pip_top_right',
    void Function(String msg, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final pr = presetById(presetId);
    final info = await _probeVideoInfo(videoPath);
    final dur = math.max<double>(2.0, info.durationSec);

    final effectiveMoments = (moments != null && moments.isNotEmpty)
        ? moments
        : _buildAutoKeyMoments(dur, autoCardCount.clamp(1, 6).toInt());

    final tempDir = await Directory.systemTemp.createTemp('ff_self_pip_');
    final cardW = (((info.width * pr.widthRatio).round()) ~/ 2) * 2;
    final safeCardW = cardW.clamp(220, 920).toInt();

    try {
      // 1. Extract stylized rounded PNG cards for each key moment
      final cardPaths = <String>[];
      for (int i = 0; i < effectiveMoments.length; i++) {
        if (_cancelRequested) throw Exception('Cancelled');
        final m = effectiveMoments[i];
        onProgress?.call(
          'Extracting key-moment card ${i + 1}/${effectiveMoments.length}...',
          (0.08 + (i / effectiveMoments.length) * 0.30).clamp(0.08, 0.38).toDouble(),
        );
        final cardPng = await generateRoundedCardPng(
          videoPath: videoPath,
          extractAtSec: m.extractFromSec.clamp(0.0, math.max<double>(0.1, dur - 0.1)).toDouble(),
          presetId: pr.id,
          cardWidthPx: safeCardW,
        );
        cardPaths.add(cardPng);
      }

      // 2. Build animated slide-in / fade-out FFmpeg overlay graph
      final outDir = FFmpegService.customOutputDir ?? p.dirname(videoPath);
      final base = p.basenameWithoutExtension(videoPath);
      final outPath = FFmpegService.uniqueOutputPath(
        p.join(outDir, '${base}_self_pip.mp4'),
        avoidOverwrite: true,
      );

      final marginX = (info.width * 0.04).round().clamp(16, 90).toInt();
      final marginY = (info.height * 0.05).round().clamp(16, 100).toInt();
      final hasAud = await FFmpegService.probeHasAudio(videoPath);

      final inputs = <String>['-y', '-i', videoPath];
      for (final cp in cardPaths) {
        inputs.addAll(['-loop', '1', '-i', cp]);
      }

      final fc = StringBuffer();
      String prevLabel = '[0:v]';
      for (int i = 0; i < effectiveMoments.length; i++) {
        final m = effectiveMoments[i];
        final st = m.showAtSec.clamp(0.0, dur).toDouble();
        final en = (st + m.durationSec).clamp(st + 0.5, dur).toDouble();
        final fadeDur = math.min<double>(0.35, (en - st) * 0.25);
        final fadeOutSt = math.max<double>(st, en - fadeDur);
        final inIdx = i + 1;
        final cardLbl = 'card$i';
        final outLbl = i == effectiveMoments.length - 1 ? 'vout' : 'ov$i';

        // Smooth alpha fade-in/fade-out on the looped RGBA card
        fc.write(
          '[$inIdx:v]format=rgba,'
          'fade=t=in:st=${st.toStringAsFixed(2)}:d=${fadeDur.toStringAsFixed(2)}:alpha=1,'
          'fade=t=out:st=${fadeOutSt.toStringAsFixed(2)}:d=${fadeDur.toStringAsFixed(2)}:alpha=1[$cardLbl];',
        );

        // Smooth slide-in motion expression based on anchor
        final String xExpr;
        final String yExpr;
        final slideExpr = 'min(1,(t-${st.toStringAsFixed(2)})/0.35)';
        switch (pr.anchor) {
          case 'top_left':
            xExpr = '$marginX-(1-$slideExpr)*60';
            yExpr = '$marginY';
            break;
          case 'bottom_right':
            xExpr = 'W-w-$marginX+(1-$slideExpr)*60';
            yExpr = 'H-h-$marginY';
            break;
          case 'center_right':
            xExpr = 'W-w-$marginX+(1-$slideExpr)*70';
            yExpr = '(H-h)/2';
            break;
          case 'top_right':
          default:
            xExpr = 'W-w-$marginX+(1-$slideExpr)*60';
            yExpr = '$marginY';
            break;
        }

        fc.write(
          "$prevLabel[$cardLbl]overlay=x='$xExpr':y='$yExpr':"
          "enable='between(t,${st.toStringAsFixed(2)},${en.toStringAsFixed(2)})':shortest=1[$outLbl]"
          '${i == effectiveMoments.length - 1 ? '' : ';'}',
        );
        prevLabel = '[$outLbl]';
      }

      onProgress?.call('Compositing animated self-frame PIP cards...', 0.48);
      await _runFfmpeg(
        [
          ...inputs,
          '-filter_complex',
          fc.toString(),
          '-map',
          '[vout]',
          if (hasAud) ...['-map', '0:a?', '-c:a', 'copy'],
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '19',
          '-pix_fmt',
          'yuv420p',
          '-movflags',
          '+faststart',
          outPath,
        ],
        totalDurSec: dur,
        onProgress: (pVal) => onProgress?.call(
          'Rendering Self-Frame PIP (${(pVal * 100).round()}%)...',
          (0.48 + pVal * 0.50).clamp(0.48, 0.98).toDouble(),
        ),
      );

      if (!File(outPath).existsSync()) {
        throw Exception('Self-Frame PIP render failed.');
      }
      onProgress?.call('Self-Frame PIP ready: ${p.basename(outPath)}', 1.0);
      return outPath;
    } finally {
      try {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  static List<SelfFrameOverlayMoment> _buildAutoKeyMoments(
    double durSec,
    int count,
  ) {
    final out = <SelfFrameOverlayMoment>[];
    final safeCount = count.clamp(1, 6).toInt();
    final spacing = durSec / (safeCount + 1);
    for (int i = 0; i < safeCount; i++) {
      // Tease/recap a crisp key moment slightly ahead (or earlier for final card)
      final showAt = (spacing * (i + 1) - 1.4).clamp(0.4, math.max<double>(0.5, durSec - 2.0)).toDouble();
      final extractFrom = (i == safeCount - 1)
          ? (durSec * 0.18).clamp(0.2, durSec - 0.2).toDouble()
          : (showAt + spacing * 0.65).clamp(0.3, durSec - 0.2).toDouble();
      out.add(SelfFrameOverlayMoment(
        extractFromSec: extractFrom,
        showAtSec: showAt,
        durationSec: math.min<double>(3.2, math.max<double>(1.4, spacing * 0.55)),
      ));
    }
    return out;
  }

  static Future<void> _runFfmpeg(
    List<String> args, {
    double totalDurSec = 10.0,
    void Function(double prog)? onProgress,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(FFmpegService.ffmpegPath, args);
    _activeProc = proc;
    final outDrain = proc.stdout.drain<void>().catchError((_) {});
    final errBuf = StringBuffer();
    final timeRx = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    try {
      await for (final line in proc.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())) {
        if (_cancelRequested) {
          try {
            proc.kill(ProcessSignal.sigkill);
          } catch (_) {}
          throw Exception('Cancelled');
        }
        errBuf.writeln(line);
        final tm = timeRx.firstMatch(line);
        if (tm != null && totalDurSec > 0.1) {
          final sec = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          onProgress?.call((sec / totalDurSec).clamp(0.02, 0.98).toDouble());
        }
      }
      final code = await proc.exitCode;
      await outDrain;
      if (code != 0) {
        final lines = errBuf.toString().trim().split('\n');
        final tail = lines.length > 4
            ? lines.sublist(lines.length - 4).join(' | ')
            : lines.join(' | ');
        throw Exception('Self-Frame Overlay FFmpeg error ($code): $tail');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }
}
