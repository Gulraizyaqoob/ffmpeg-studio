import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import '../models/audio_spectrum_presets.dart';
import '../models/editor_models.dart';
import '../widgets/color_picker_dialog.dart';

/// Cached 25fps x 32-band real audio frequency envelope extracted via FFmpeg PCM decode.
class AudioSpectrumData {
  final String sourcePath;
  final int fps;
  final int bandCount;
  final List<Float32List> frames;

  const AudioSpectrumData({
    required this.sourcePath,
    required this.fps,
    required this.bandCount,
    required this.frames,
  });

  double get durationSec => frames.length / math.max(1, fps);

  /// Interpolates exact frequency band levels [0.0..1.0] at [timeSec] for any target [outBars].
  List<double> sampleAt(
    double timeSec, {
    required int outBars,
    required double sensitivity,
  }) {
    final n = outBars.clamp(8, 64);
    if (frames.isEmpty) return List<double>.filled(n, 0.05);
    final exactIdx = (timeSec.clamp(0.0, 99999.0) * fps);
    final i0 = exactIdx.floor().clamp(0, frames.length - 1);
    final i1 = (i0 + 1).clamp(0, frames.length - 1);
    final frac = (exactIdx - i0).clamp(0.0, 1.0);
    final f0 = frames[i0];
    final f1 = frames[i1];
    final out = List<double>.filled(n, 0.0);
    final maxBand = bandCount - 1;
    for (int i = 0; i < n; i++) {
      final pos = (i / math.max(1, n - 1)) * maxBand;
      final b0 = pos.floor().clamp(0, maxBand);
      final b1 = (b0 + 1).clamp(0, maxBand);
      final bf = pos - b0;
      final v0 = f0[b0] * (1.0 - bf) + f0[b1] * bf;
      final v1 = f1[b0] * (1.0 - bf) + f1[b1] * bf;
      final raw = (v0 * (1.0 - frac) + v1 * frac) * sensitivity;
      out[i] = raw.clamp(0.02, 1.0);
    }
    return out;
  }
}

/// Fast Pure-Dart + FFmpeg Audio Frequency Analyzer with In-Memory Cache.
class AudioSpectrumAnalyzer {
  static const int _sampleRate = 8000;
  static const int _fps = 25;
  static const int _bands = 32;

  static final Map<String, AudioSpectrumData> _cache = {};
  static final Map<String, Future<AudioSpectrumData?>> _inflight = {};

  static String _cacheKey(String filePath) {
    try {
      final stat = File(filePath).statSync();
      return '${filePath.toLowerCase()}|${stat.size}|${stat.modified.millisecondsSinceEpoch}';
    } catch (_) {
      return filePath.toLowerCase();
    }
  }

  static AudioSpectrumData? cachedFor(String? filePath) {
    if (filePath == null || filePath.isEmpty) return null;
    return _cache[_cacheKey(filePath)];
  }

  /// Ensures real audio FFT/band analysis is loaded for [filePath].
  /// Returns cached data instantly if already analyzed; otherwise runs FFmpeg once in ~0.3s!
  static Future<AudioSpectrumData?> analyzeFile(
    String filePath, {
    required String ffmpegExePath,
  }) async {
    if (filePath.isEmpty || !File(filePath).existsSync()) return null;
    final key = _cacheKey(filePath);
    if (_cache.containsKey(key)) return _cache[key];
    if (_inflight.containsKey(key)) return _inflight[key];

    final fut = _extractBandsWithFfmpeg(filePath, ffmpegExePath).then((data) {
      _inflight.remove(key);
      if (data != null) {
        if (_cache.length > 24) {
          _cache.remove(_cache.keys.first);
        }
        _cache[key] = data;
      }
      return data;
    }).catchError((_) {
      _inflight.remove(key);
      return null;
    });
    _inflight[key] = fut;
    return fut;
  }

  static Future<AudioSpectrumData?> _extractBandsWithFfmpeg(
    String filePath,
    String ffmpegExePath,
  ) async {
    // Cap decoding cleanly at 15 minutes (900s) for memory efficiency on desktop PCs
    final proc = await Process.start(ffmpegExePath, [
      '-v',
      'error',
      '-t',
      '900',
      '-i',
      filePath,
      '-vn',
      '-ac',
      '1',
      '-ar',
      '$_sampleRate',
      '-f',
      's16le',
      'pipe:1',
    ]);

    final chunks = BytesBuilder(copy: false);
    final outSub = proc.stdout.listen(chunks.add);
    final errDrain = proc.stderr.drain<void>();
    final code = await proc.exitCode;
    await outSub.cancel();
    await errDrain;

    final rawBytes = chunks.takeBytes();
    if (code != 0 && rawBytes.length < 640) return null;
    if (rawBytes.length < 640) return null;

    final sampleCount = rawBytes.length ~/ 2;
    final bd = ByteData.sublistView(rawBytes);
    final samplesPerFrame = _sampleRate ~/ _fps; // 320 samples = 40ms
    final frameCount = math.max(1, sampleCount ~/ samplesPerFrame);

    // Precompute Goertzel coefficients for 32 logarithmically spaced frequencies (65 Hz .. 3700 Hz)
    final coeffs = Float64List(_bands);
    for (int b = 0; b < _bands; b++) {
      final freq = 65.0 * math.pow(3700.0 / 65.0, b / (_bands - 1)).toDouble();
      final k = (samplesPerFrame * freq) / _sampleRate;
      final omega = (2.0 * math.pi * k) / samplesPerFrame;
      coeffs[b] = 2.0 * math.cos(omega);
    }

    // Hann window
    final window = Float64List(samplesPerFrame);
    for (int i = 0; i < samplesPerFrame; i++) {
      window[i] = 0.5 * (1.0 - math.cos((2.0 * math.pi * i) / (samplesPerFrame - 1)));
    }

    final rawFrames = <Float32List>[];
    final frameSamples = Float64List(samplesPerFrame);
    double globalPeak = 0.0001;

    for (int f = 0; f < frameCount; f++) {
      final baseSample = f * samplesPerFrame;
      for (int i = 0; i < samplesPerFrame; i++) {
        final idx = (baseSample + i) * 2;
        final s16 = (idx + 1 < rawBytes.length)
            ? bd.getInt16(idx, Endian.little)
            : 0;
        frameSamples[i] = (s16 / 32768.0) * window[i];
      }

      final energies = Float32List(_bands);
      for (int b = 0; b < _bands; b++) {
        final c = coeffs[b];
        double s0 = 0.0;
        double s1 = 0.0;
        double s2 = 0.0;
        for (int i = 0; i < samplesPerFrame; i++) {
          s0 = frameSamples[i] + c * s1 - s2;
          s2 = s1;
          s1 = s0;
        }
        final power = (s1 * s1 + s2 * s2 - c * s1 * s2).abs();
        // Perceptual boost for higher frequencies + log compression so voice & music look lively!
        final trebleBoost = 1.0 + (b / _bands) * 1.45;
        final mag = math.sqrt(power) * trebleBoost / samplesPerFrame;
        energies[b] = mag;
        if (mag > globalPeak) globalPeak = mag;
      }
      rawFrames.add(energies);
    }

    // Normalize + smooth attack/release inertia across frames for buttery 25fps motion!
    final normFrames = <Float32List>[];
    final prev = Float32List(_bands);
    final invPeak = 1.0 / math.max(0.002, globalPeak * 0.82);

    for (int f = 0; f < rawFrames.length; f++) {
      final src = rawFrames[f];
      final dst = Float32List(_bands);
      for (int b = 0; b < _bands; b++) {
        final lin = (src[b] * invPeak).clamp(0.0, 1.4);
        // Gentle power curve so quiet speech still dances nicely while loud peaks stay crisp
        final shaped = math.pow(lin.clamp(0.0, 1.0), 0.72).toDouble();
        final pVal = prev[b];
        // Fast attack (0.68), smooth release (0.34)
        final smoothed = shaped > pVal
            ? (pVal + (shaped - pVal) * 0.68)
            : (pVal + (shaped - pVal) * 0.34);
        prev[b] = smoothed;
        dst[b] = smoothed.clamp(0.02, 1.0);
      }
      normFrames.add(dst);
    }

    return AudioSpectrumData(
      sourcePath: filePath,
      fps: _fps,
      bandCount: _bands,
      frames: normFrames,
    );
  }

  /// Generates a lively synthetic preview wave (for Audio Tab thumbnails OR before real PCM finishes loading).
  static List<double> previewBands(double tSec, {required int count}) {
    final n = count.clamp(8, 64);
    final out = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      final x = i / math.max(1, n - 1);
      final bell = math.sin(x * math.pi).clamp(0.22, 1.0);
      final w1 = math.sin(tSec * 4.4 + i * 0.48);
      final w2 = math.cos(tSec * 7.2 - i * 0.31);
      final beat = 0.5 + 0.5 * math.sin(tSec * 3.1);
      final v = (0.14 + 0.52 * (0.5 + 0.5 * w1) + 0.28 * (0.5 + 0.5 * w2)) *
          bell *
          (0.65 + 0.35 * beat);
      out[i] = v.clamp(0.06, 0.98);
    }
    return out;
  }
}

/// Unified Flutter Canvas Renderer for ALL 20 Audio-Reactive Spectrum Designs!
/// Used identically in Audio Tab thumbnails, Live 60fps Preview, and FFmpeg Final Export.
class AudioSpectrumRenderer {
  static void paint({
    required Canvas canvas,
    required Size size,
    required LayerStyle style,
    required List<double> bands,
    double timeSec = 0.0,
    double opacity = 1.0,
  }) {
    if (bands.isEmpty || size.width < 8 || size.height < 8) return;
    final preset = AudioSpectrumLibrary.byId(style.spectrumPresetId) ??
        AudioSpectrumLibrary.allPresets.first;
    final kind = preset.styleKind;
    final c1 = ColorUtils.parseColor(style.spectrumColor1, fallback: const Color(0xFF06B6D4));
    final c2 = ColorUtils.parseColor(style.spectrumColor2, fallback: const Color(0xFFA855F7));
    final glow = style.spectrumGlow.clamp(0.0, 1.0);
    final thick = style.spectrumThickness.clamp(0.3, 2.2);
    final alpha = opacity.clamp(0.0, 1.0);
    if (alpha <= 0.01) return;

    final n = bands.length;
    final rect = Offset.zero & size;
    final unit = (math.min(size.width, size.height) / 360.0).clamp(0.18, 4.0);

    Color colorForRatio(double ratio) {
      if (kind == 'rainbow_bars') {
        final hue = ((ratio * 320.0) + (timeSec * 40.0)) % 360.0;
        return HSVColor.fromAHSV(alpha, hue, 0.90, 1.0).toColor();
      }
      if (kind == 'fire_bars') {
        final col = Color.lerp(const Color(0xFFDC2626), const Color(0xFFFEF08A), ratio.clamp(0.0, 1.0))!;
        return col.withOpacity(alpha);
      }
      if (kind == 'royal_gold') {
        final col = Color.lerp(const Color(0xFFB45309), const Color(0xFFFEF08A), ratio.clamp(0.0, 1.0))!;
        return col.withOpacity(alpha);
      }
      return (Color.lerp(c1, c2, ratio.clamp(0.0, 1.0)) ?? c1).withOpacity(alpha);
    }

    Paint makeGlowPaint(Color col, {double blurScale = 1.0}) => Paint()
      ..color = col.withOpacity((0.45 * glow * alpha).clamp(0.0, 0.75))
      ..maskFilter = MaskFilter.blur(
        BlurStyle.normal,
        (10.0 * glow * blurScale * unit).clamp(1.0, 32.0),
      )
      ..isAntiAlias = true;

    // =========================================================================
    // 1. CIRCULAR / ROUND SPECTRUMS (circle_bars, circle_mirror, circle_dots, circle_wave, pulse_rings)
    // =========================================================================
    if (kind == 'circle_bars' ||
        kind == 'circle_mirror' ||
        kind == 'circle_dots' ||
        kind == 'circle_wave' ||
        kind == 'pulse_rings') {
      final center = Offset(size.width * 0.5, size.height * 0.5);
      final minDim = math.min(size.width, size.height);
      final baseR = minDim * 0.27;
      final maxLen = minDim * 0.21;

      if (kind == 'pulse_rings') {
        final bass = bands.take(6).fold<double>(0.0, (a, b) => a + b) /
            math.max(1, math.min(6, n));
        final mid = bands.skip(n ~/ 3).take(8).fold<double>(0.0, (a, b) => a + b) /
            math.max(1, math.min(8, n));
        final ringCount = 5;
        for (int rIdx = 0; rIdx < ringCount; rIdx++) {
          final frac = rIdx / (ringCount - 1);
          final energy = rIdx.isEven ? bass : mid;
          final rad = (minDim * (0.12 + frac * 0.30)) + energy * (minDim * 0.08);
          final col = colorForRatio(frac);
          final sw = ((5.5 - frac * 2.5) * thick * unit).clamp(1.5, 16.0);
          if (glow > 0.1) {
            canvas.drawCircle(
              center,
              rad,
              makeGlowPaint(col)
                ..style = PaintingStyle.stroke
                ..strokeWidth = sw * 2.2,
            );
          }
          canvas.drawCircle(
            center,
            rad,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = sw
              ..color = col.withOpacity(((1.0 - frac * 0.45) * alpha).clamp(0.1, 1.0))
              ..isAntiAlias = true,
          );
        }
        // Center pulsing core
        canvas.drawCircle(
          center,
          minDim * (0.07 + bass * 0.04),
          Paint()
            ..shader = RadialGradient(
              colors: [c1.withOpacity(alpha), c2.withOpacity(0.15 * alpha)],
            ).createShader(Rect.fromCircle(center: center, radius: minDim * 0.14)),
        );
        return;
      }

      if (kind == 'circle_wave') {
        final path = Path();
        final pts = <Offset>[];
        for (int i = 0; i < n; i++) {
          final ang = (i / n) * math.pi * 2.0 - math.pi / 2.0;
          final r = baseR + bands[i] * maxLen;
          pts.add(Offset(center.dx + math.cos(ang) * r, center.dy + math.sin(ang) * r));
        }
        if (pts.length >= 3) {
          for (int i = 0; i < pts.length; i++) {
            final p0 = pts[i];
            final p1 = pts[(i + 1) % pts.length];
            final midPt = Offset((p0.dx + p1.dx) * 0.5, (p0.dy + p1.dy) * 0.5);
            if (i == 0) {
              path.moveTo(midPt.dx, midPt.dy);
            } else {
              path.quadraticBezierTo(p0.dx, p0.dy, midPt.dx, midPt.dy);
            }
          }
          path.close();
          canvas.drawPath(
            path,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  c1.withOpacity(0.18 * alpha),
                  c2.withOpacity(0.38 * alpha),
                ],
              ).createShader(Rect.fromCircle(center: center, radius: baseR + maxLen))
              ..isAntiAlias = true,
          );
          final sw = (4.0 * thick * unit).clamp(1.5, 12.0);
          if (glow > 0.1) {
            canvas.drawPath(
              path,
              makeGlowPaint(c1)
                ..style = PaintingStyle.stroke
                ..strokeWidth = sw * 2.4,
            );
          }
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = sw
              ..shader = SweepGradient(colors: [c1, c2, c1])
                  .createShader(Rect.fromCircle(center: center, radius: baseR + maxLen))
              ..isAntiAlias = true,
          );
        }
        return;
      }

      // Base ring outline
      canvas.drawCircle(
        center,
        baseR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (2.5 * unit).clamp(1.0, 6.0)
          ..color = c1.withOpacity(0.55 * alpha)
          ..isAntiAlias = true,
      );

      final barW = ((2.0 * math.pi * baseR / n) * 0.48 * thick).clamp(2.0, 22.0);
      for (int i = 0; i < n; i++) {
        final ratio = i / math.max(1, n - 1);
        final ang = (i / n) * math.pi * 2.0 - math.pi / 2.0;
        final cosA = math.cos(ang);
        final sinA = math.sin(ang);
        final val = bands[i];
        final col = colorForRatio(ratio);

        if (kind == 'circle_dots') {
          final r = baseR + (8.0 * unit) + val * maxLen;
          final dotR = (barW * 0.65 * (0.7 + val * 0.6)).clamp(2.0, 16.0);
          final pt = Offset(center.dx + cosA * r, center.dy + sinA * r);
          if (glow > 0.1) {
            canvas.drawCircle(pt, dotR * 1.6, makeGlowPaint(col));
          }
          canvas.drawCircle(pt, dotR, Paint()..color = col..isAntiAlias = true);
        } else {
          final innerR = kind == 'circle_mirror'
              ? (baseR - val * maxLen * 0.55).clamp(minDim * 0.08, baseR)
              : baseR;
          final outerR = baseR + math.max(4.0 * unit, val * maxLen);
          final p1 = Offset(center.dx + cosA * innerR, center.dy + sinA * innerR);
          final p2 = Offset(center.dx + cosA * outerR, center.dy + sinA * outerR);
          final linePaint = Paint()
            ..color = col
            ..strokeWidth = barW
            ..strokeCap = StrokeCap.round
            ..isAntiAlias = true;
          if (glow > 0.15) {
            canvas.drawLine(
              p1,
              p2,
              makeGlowPaint(col)
                ..strokeWidth = barW * 1.6
                ..strokeCap = StrokeCap.round,
            );
          }
          canvas.drawLine(p1, p2, linePaint);
        }
      }
      return;
    }

    // =========================================================================
    // 2. WAVEFORM / MOUNTAIN / CYBER SPIKE / VOICE ECG
    // =========================================================================
    if (kind == 'smooth_wave' ||
        kind == 'mountain_fill' ||
        kind == 'cyber_spike' ||
        kind == 'voice_ecg') {
      final padX = size.width * 0.04;
      final usableW = size.width - padX * 2;
      final midY = kind == 'mountain_fill' ? size.height * 0.88 : size.height * 0.5;
      final amp = kind == 'mountain_fill' ? size.height * 0.78 : size.height * 0.42;
      final sw = (4.2 * thick * unit).clamp(1.6, 14.0);

      if (kind == 'mountain_fill') {
        for (int layerIdx = 0; layerIdx < 2; layerIdx++) {
          final path = Path()..moveTo(padX, midY);
          final scale = layerIdx == 0 ? 1.0 : 0.68;
          for (int i = 0; i < n; i++) {
            final x = padX + (i / math.max(1, n - 1)) * usableW;
            final v = bands[(i + layerIdx * 2) % n] * scale;
            final y = midY - v * amp;
            if (i == 0) {
              path.lineTo(x, y);
            } else {
              final prevX = padX + ((i - 1) / math.max(1, n - 1)) * usableW;
              final prevV = bands[((i - 1) + layerIdx * 2) % n] * scale;
              final prevY = midY - prevV * amp;
              final cx = (prevX + x) * 0.5;
              path.cubicTo(cx, prevY, cx, y, x, y);
            }
          }
          path.lineTo(padX + usableW, midY);
          path.close();
          canvas.drawPath(
            path,
            Paint()
              ..shader = LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  (layerIdx == 0 ? c1 : c2).withOpacity((layerIdx == 0 ? 0.62 : 0.45) * alpha),
                  (layerIdx == 0 ? c2 : c1).withOpacity(0.06 * alpha),
                ],
              ).createShader(rect)
              ..isAntiAlias = true,
          );
          if (layerIdx == 0) {
            canvas.drawPath(
              path,
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = sw * 0.7
                ..color = c1.withOpacity(alpha)
                ..isAntiAlias = true,
            );
          }
        }
        return;
      }

      final path = Path();
      for (int i = 0; i < n; i++) {
        final x = padX + (i / math.max(1, n - 1)) * usableW;
        final sign = (kind == 'voice_ecg' || kind == 'cyber_spike')
            ? (i.isEven ? -1.0 : 1.0)
            : math.sin(i * 0.75 + timeSec * 5.0);
        final y = midY + sign * bands[i] * amp;
        if (i == 0) {
          path.moveTo(x, y);
        } else if (kind == 'smooth_wave') {
          final prevX = padX + ((i - 1) / math.max(1, n - 1)) * usableW;
          final prevSign = math.sin((i - 1) * 0.75 + timeSec * 5.0);
          final prevY = midY + prevSign * bands[i - 1] * amp;
          final cx = (prevX + x) * 0.5;
          path.cubicTo(cx, prevY, cx, y, x, y);
        } else {
          path.lineTo(x, y);
        }
      }

      if (kind == 'cyber_spike') {
        canvas.drawPath(
          path.shift(Offset(4.0 * unit, 0)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw * 0.8
            ..color = c2.withOpacity(0.65 * alpha)
            ..isAntiAlias = true,
        );
      }
      if (glow > 0.1) {
        canvas.drawPath(
          path,
          makeGlowPaint(c1)
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw * 2.4,
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..shader = LinearGradient(colors: [c1, c2]).createShader(rect)
          ..isAntiAlias = true,
      );
      return;
    }

    // =========================================================================
    // 3. BAR, SQUARE LED, DOTS & CAPSULE SPECTRUMS
    // =========================================================================
    final padX = size.width * 0.04;
    final padY = size.height * 0.08;
    final usableW = size.width - padX * 2;
    final usableH = size.height - padY * 2;
    final slotW = usableW / n;
    final double barW = (slotW * (kind == 'tall_bars' ? 0.56 : 0.66) * thick)
        .clamp(1.2, math.max<double>(1.5, slotW * 0.90))
        .toDouble();
    final bool mirrored = style.spectrumMirror ||
        kind == 'mirror_bars' ||
        kind == 'capsule_mirror' ||
        kind == 'mini_pill';

    // Compact Podcast Pill background capsule for mini_pill
    if (kind == 'mini_pill') {
      final pillRect = Rect.fromLTWH(0, size.height * 0.12, size.width, size.height * 0.76);
      final rr = RRect.fromRectAndRadius(pillRect, Radius.circular(pillRect.height * 0.5));
      canvas.drawRRect(
        rr,
        Paint()..color = const Color(0xFF0B1120).withOpacity(0.76 * alpha),
      );
      canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = (2.0 * unit).clamp(1.0, 4.0)
          ..color = c2.withOpacity(0.70 * alpha),
      );
    }

    for (int i = 0; i < n; i++) {
      final ratio = i / math.max(1, n - 1);
      final val = bands[i];
      final cx = padX + (i + 0.5) * slotW;
      final col = colorForRatio(ratio);

      if (kind == 'square_led' || kind == 'dot_matrix') {
        const segCount = 12;
        final activeSegs = (val * segCount).ceil().clamp(1, segCount);
        final segGap = (3.5 * unit).clamp(1.2, 8.0);
        final segH = ((usableH - segGap * (segCount - 1)) / segCount).clamp(2.0, 28.0);
        for (int s = 0; s < activeSegs; s++) {
          final sf = s / (segCount - 1);
          final segCol = kind == 'square_led'
              ? (sf > 0.78
                  ? const Color(0xFFEF4444)
                  : (sf > 0.55 ? const Color(0xFFFACC15) : c1))
                  .withOpacity(alpha)
              : colorForRatio(sf);
          final yBot = size.height - padY - s * (segH + segGap);
          final segRect = Rect.fromLTWH(cx - barW * 0.5, yBot - segH, barW, segH);
          if (kind == 'dot_matrix') {
            final rad = math.min(barW, segH) * 0.46;
            canvas.drawCircle(segRect.center, rad, Paint()..color = segCol..isAntiAlias = true);
          } else {
            canvas.drawRRect(
              RRect.fromRectAndRadius(segRect, Radius.circular(2.0 * unit)),
              Paint()..color = segCol..isAntiAlias = true,
            );
          }
        }
        continue;
      }

      if (kind == 'dots_wave') {
        final dotR = (barW * 0.52).clamp(2.5, 18.0);
        final yTop = mirrored
            ? (size.height * 0.5 - val * (usableH * 0.44))
            : (size.height - padY - val * usableH);
        if (glow > 0.1) {
          canvas.drawCircle(Offset(cx, yTop), dotR * 1.7, makeGlowPaint(col));
        }
        canvas.drawCircle(Offset(cx, yTop), dotR, Paint()..color = col..isAntiAlias = true);
        if (mirrored) {
          final yBot = size.height * 0.5 + val * (usableH * 0.44);
          canvas.drawCircle(
            Offset(cx, yBot),
            dotR * 0.85,
            Paint()..color = col.withOpacity(0.72 * alpha)..isAntiAlias = true,
          );
        }
        continue;
      }

      // Standard / Mirror / Tall / Capsule / Rainbow / Gold / Fire Bars
      final double minBarH =
          math.min<double>(usableH * 0.5, math.max<double>(barW, 4.0 * unit));
      final double hBar = (val * usableH * (kind == 'mini_pill' ? 0.62 : 0.96))
          .clamp(minBarH, math.max<double>(minBarH, usableH))
          .toDouble();
      final topY = mirrored ? (size.height * 0.5 - hBar * 0.5) : (size.height - padY - hBar);
      final barRect = Rect.fromLTWH(cx - barW * 0.5, topY, barW, hBar);
      final radius = (kind == 'tall_bars')
          ? (barW * 0.25)
          : (barW * 0.5);
      final rr = RRect.fromRectAndRadius(barRect, Radius.circular(radius));

      if (glow > 0.15) {
        canvas.drawRRect(rr, makeGlowPaint(col, blurScale: 0.9));
      }

      if (kind == 'fire_bars' || kind == 'royal_gold') {
        canvas.drawRRect(
          rr,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.bottomCenter,
              end: Alignment.topCenter,
              colors: kind == 'fire_bars'
                  ? [
                      const Color(0xFFDC2626).withOpacity(alpha),
                      const Color(0xFFF97316).withOpacity(alpha),
                      const Color(0xFFFEF08A).withOpacity(alpha),
                    ]
                  : [
                      const Color(0xFFB45309).withOpacity(alpha),
                      const Color(0xFFFACC15).withOpacity(alpha),
                      const Color(0xFFFEF9C3).withOpacity(alpha),
                    ],
            ).createShader(barRect)
            ..isAntiAlias = true,
        );
      } else {
        canvas.drawRRect(rr, Paint()..color = col..isAntiAlias = true);
      }
    }
  }
}

/// CustomPainter wrapper for Live Preview & Audio Tab Thumbnails
class AudioSpectrumPainter extends CustomPainter {
  final LayerStyle style;
  final List<double> bands;
  final double timeSec;
  final double opacity;

  const AudioSpectrumPainter({
    required this.style,
    required this.bands,
    this.timeSec = 0.0,
    this.opacity = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    AudioSpectrumRenderer.paint(
      canvas: canvas,
      size: size,
      style: style,
      bands: bands,
      timeSec: timeSec,
      opacity: opacity,
    );
  }

  @override
  bool shouldRepaint(covariant AudioSpectrumPainter oldDelegate) => true;
}

/// FFmpeg Export Rasterizer for Audio-Reactive Spectrum Layers!
/// Renders exact audio-linked transparent RGBA frames to a fast FFmpeg concat sequence.
class AudioSpectrumExportHelper {
  static Future<({String concatPath, double startSec, double endSec})>
      prepareSpectrumConcat({
    required LayerStyle style,
    required String? audioPath,
    required String ffmpegExePath,
    required String tempDirPath,
    required String prefix,
    required int outW,
    required int outH,
    required double xPos,
    required double yPos,
    required int layerSize,
    required double startSec,
    required double endSec,
    void Function(String msg)? onStatus,
  }) async {
    onStatus?.call('Analyzing audio frequencies for Spectrum Visualizer...');
    AudioSpectrumData? analysis;
    if (audioPath != null && audioPath.isNotEmpty && File(audioPath).existsSync()) {
      analysis = await AudioSpectrumAnalyzer.analyzeFile(
        audioPath,
        ffmpegExePath: ffmpegExePath,
      );
    }

    final dur = (endSec - startSec).clamp(0.3, 600.0);
    // 20 fps gives silky-smooth audio-reactive motion while rendering rapidly on any CPU!
    const fps = 20.0;
    final step = 1.0 / fps;
    final totalFrames = (dur * fps).ceil().clamp(4, 3600);

    final unit = (outH / 1080.0).clamp(0.18, 4.0);
    final double boxH = (layerSize * unit * style.scale.clamp(0.2, 4.0))
        .clamp(48.0, math.max<double>(48.0, outH * 0.96))
        .toDouble();
    final preset = AudioSpectrumLibrary.byId(style.spectrumPresetId);
    final isRound = preset?.category == 'round';
    final double boxW = isRound
        ? boxH
        : (boxH * 2.35)
            .clamp(120.0, math.max<double>(120.0, outW * 0.96))
            .toDouble();
    final cx = xPos * outW;
    final cy = yPos * outH;
    final left = cx - boxW * 0.5;
    final top = cy - boxH * 0.5;

    final concatLines = <String>['ffconcat version 1.0'];
    String safeConcatPath(String rawPath) =>
        rawPath.replaceAll('\\', '/').replaceAll("'", "'\\''");
    String? lastPng;

    for (int f = 0; f < totalFrames; f++) {
      final localT = f * step;
      final globalT = startSec + localT;
      final bands = analysis != null
          ? analysis.sampleAt(
              globalT,
              outBars: style.spectrumBarCount,
              sensitivity: style.spectrumSensitivity,
            )
          : AudioSpectrumAnalyzer.previewBands(
              globalT,
              count: style.spectrumBarCount,
            );

      final pngPath = p.join(tempDirPath, '${prefix}_sp$f.png');
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec, Rect.fromLTWH(0, 0, outW.toDouble(), outH.toDouble()));
      canvas.save();
      canvas.translate(cx, cy);
      if (style.rotation.abs() > 0.05) {
        canvas.rotate(style.rotation * math.pi / 180.0);
      }
      canvas.translate(left - cx, top - cy);
      AudioSpectrumRenderer.paint(
        canvas: canvas,
        size: Size(boxW, boxH),
        style: style,
        bands: bands,
        timeSec: globalT,
        opacity: style.opacity,
      );
      canvas.restore();

      final pic = rec.endRecording();
      final img = await pic.toImage(math.max(2, outW), math.max(2, outH));
      try {
        final bd = await img.toByteData(format: ui.ImageByteFormat.png);
        if (bd != null) {
          await File(pngPath).writeAsBytes(bd.buffer.asUint8List(), flush: true);
        }
      } finally {
        img.dispose();
        pic.dispose();
      }

      concatLines.add("file '${safeConcatPath(pngPath)}'");
      concatLines.add('duration ${step.toStringAsFixed(4)}');
      lastPng = pngPath;
    }

    if (lastPng != null) {
      concatLines.add("file '${safeConcatPath(lastPng)}'");
    }

    final concatPath = p.join(tempDirPath, '${prefix}_spec_concat.txt');
    await File(concatPath).writeAsString(concatLines.join('\n'), flush: true);
    return (concatPath: concatPath, startSec: startSec, endSec: endSec);
  }
}
