import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../models/editor_models.dart';
import 'ffmpeg_service.dart';

/// Unified Pro Studio Engine powering ALL 12 Pro Tab Features:
/// 1) Speed Ramping (Velocity Curves)
/// 2) Smooth 60fps Optical Flow / AI Slow-Mo (minterpolate)
/// 3) Video Upscaler & Denoiser (1080p / 2K / 4K + hqdn3d + unsharp)
/// 4) Pro Split-Screen & PIP Layouts (Side-by-Side, Top/Bottom, 3-Grid, 4-Grid, Facecam PIP)
/// 5) Optical Motion Tracking / Auto-Follow (Pure-Dart Block-Matching SAD Tracker!)
/// 6) Smart Face / Plate / Logo Blur & Mosaic Censor
/// 7) Pro Audio Mastering Rack (10-Band EQ + Compressor + De-Esser + -14 LUFS Loudness)
/// 8) Auto Scene Detection & Smart Cut Splitter
/// 9) Smart Thumbnail Best-Frame Extractor
/// 10) Reverse Video, Boomerang & Seamless Loop Maker
/// 11) Pro Proxy Media Workflow (Zero-Lag 4K Editing + Original-Quality Export)
/// 12) Smart Auto-Chapters & YouTube Description Generator
class ProStudioService {
  static bool _cancelRequested = false;
  static Process? _activeProc;

  static bool get isCancelRequested => _cancelRequested;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
    FFmpegService.cancelActiveTask();
  }

  static void _resetCancel() {
    _cancelRequested = false;
    FFmpegService.resetCancelFlag();
  }

  static String _buildOutPath(String inputPath, String suffix, {String ext = '.mp4'}) {
    final dir = FFmpegService.customOutputDir ?? p.dirname(inputPath);
    final base = p.basenameWithoutExtension(inputPath);
    return FFmpegService.uniqueOutputPath(
      p.join(dir, '$base$suffix$ext'),
      avoidOverwrite: true,
    );
  }

  static Future<double> _probeDur(String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
      final m = RegExp(r'Duration:\s(\d+):(\d+):(\d+\.\d+)')
          .firstMatch(res.stderr.toString());
      if (m != null) {
        return (double.parse(m.group(1)!) * 3600) +
            (double.parse(m.group(2)!) * 60) +
            double.parse(m.group(3)!);
      }
    } catch (_) {}
    return 10.0;
  }

  static Future<({int width, int height})> probeDimensions(String path) async {
    try {
      final res = await Process.run(FFmpegService.ffmpegPath, ['-i', path]);
      final err = res.stderr.toString();
      final m = RegExp(r'Video:.*?,\s*(\d{2,5})x(\d{2,5})').firstMatch(err);
      if (m != null) {
        final w = int.tryParse(m.group(1)!) ?? 1920;
        final h = int.tryParse(m.group(2)!) ?? 1080;
        final rotated = RegExp(r'rotation of\s+-?(?:90|270)', caseSensitive: false)
            .hasMatch(err);
        return (width: rotated ? h : w, height: rotated ? w : h);
      }
    } catch (_) {}
    return (width: 1920, height: 1080);
  }

  static Future<void> _runFfmpeg(
    List<String> args, {
    double totalDurSec = 10.0,
    void Function(double prog)? onProgress,
  }) async {
    if (_cancelRequested) throw Exception('Cancelled');
    final proc = await Process.start(FFmpegService.ffmpegPath, args);
    _activeProc = proc;
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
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
      await stdoutDrain;
      if (code != 0) {
        final tail = errBuf.toString().trim().split('\n');
        final shortErr = tail.length > 4
            ? tail.sublist(tail.length - 4).join(' | ')
            : tail.join(' | ');
        throw Exception('FFmpeg error ($code): $shortErr');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }

  // ===========================================================================
  // 1. PRO SPEED RAMPING (Velocity Curves: Hero, Bullet, Montage, Jump-In, Slow-Out)
  // ===========================================================================
  static const List<({String id, String name, String desc, List<({double frac, double speed})> segs})>
      speedRampPresets = [
    (
      id: 'hero',
      name: 'Hero Moment',
      desc: 'Fast 2.2x -> Dramatic 0.45x -> Fast 2.0x',
      segs: [
        (frac: 0.25, speed: 2.2),
        (frac: 0.50, speed: 0.45),
        (frac: 0.25, speed: 2.0),
      ],
    ),
    (
      id: 'bullet',
      name: 'Bullet Time',
      desc: 'Normal -> Ultra-Slow 0.35x -> Normal',
      segs: [
        (frac: 0.30, speed: 1.4),
        (frac: 0.40, speed: 0.35),
        (frac: 0.30, speed: 1.5),
      ],
    ),
    (
      id: 'montage',
      name: 'Reels Velocity Montage',
      desc: 'Fast -> Slow -> Fast -> Slow beat curve',
      segs: [
        (frac: 0.25, speed: 2.5),
        (frac: 0.25, speed: 0.5),
        (frac: 0.25, speed: 2.5),
        (frac: 0.25, speed: 0.5),
      ],
    ),
    (
      id: 'jump_in',
      name: 'Fast Whip Intro',
      desc: '3.0x speed-up intro into crisp 1.0x',
      segs: [
        (frac: 0.30, speed: 3.0),
        (frac: 0.70, speed: 1.0),
      ],
    ),
    (
      id: 'slow_out',
      name: 'Cinematic Slow Outro',
      desc: '1.2x normal easing into 0.4x slow-mo end',
      segs: [
        (frac: 0.55, speed: 1.2),
        (frac: 0.45, speed: 0.40),
      ],
    ),
    (
      id: 'flash_burst',
      name: 'Flash Burst',
      desc: '0.5x -> 3.5x super burst -> 0.5x',
      segs: [
        (frac: 0.30, speed: 0.55),
        (frac: 0.40, speed: 3.2),
        (frac: 0.30, speed: 0.55),
      ],
    ),
  ];

  static Future<String> applySpeedRamp(
    String inputPath, {
    required String presetId,
    bool keepAudio = true,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final preset = speedRampPresets.firstWhere(
      (p) => p.id == presetId,
      orElse: () => speedRampPresets.first,
    );
    final dur = await _probeDur(inputPath);
    if (dur < 0.6) throw Exception('Video clip is too short for Speed Ramp.');
    final hasAud = keepAudio && await FFmpegService.probeHasAudio(inputPath);
    final outPath = _buildOutPath(inputPath, '_ramp_${preset.id}');

    onStatus?.call('Applying Speed Ramp (${preset.name})...');
    final filters = <String>[];
    final concatInputs = <String>[];
    double cursor = 0.0;
    double estOutDur = 0.0;

    for (int i = 0; i < preset.segs.length; i++) {
      final seg = preset.segs[i];
      final s0 = cursor;
      final s1 = (i == preset.segs.length - 1) ? dur : (cursor + dur * seg.frac);
      cursor = s1;
      final sp = seg.speed.clamp(0.25, 4.0).toDouble();
      estOutDur += (s1 - s0) / sp;

      filters.add(
        '[0:v]trim=start=${s0.toStringAsFixed(3)}:end=${s1.toStringAsFixed(3)},'
        'setpts=(PTS-STARTPTS)/${sp.toStringAsFixed(4)},fps=30[v$i]',
      );
      if (hasAud) {
        final atempo = FFmpegService.buildAtempoFilterChain(sp);
        filters.add(
          '[0:a]atrim=start=${s0.toStringAsFixed(3)}:end=${s1.toStringAsFixed(3)},'
          'asetpts=PTS-STARTPTS,$atempo[a$i]',
        );
        concatInputs.add('[v$i][a$i]');
      } else {
        concatInputs.add('[v$i]');
      }
    }

    final n = preset.segs.length;
    if (hasAud) {
      filters.add('${concatInputs.join()}concat=n=$n:v=1:a=1[vout][aout]');
    } else {
      filters.add('${concatInputs.join()}concat=n=$n:v=1:a=0[vout]');
    }

    await _runFfmpeg(
      [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        filters.join(';'),
        '-map',
        '[vout]',
        if (hasAud) ...['-map', '[aout]', '-c:a', 'aac', '-b:a', '192k'] else '-an',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '19',
        '-pix_fmt',
        'yuv420p',
        outPath,
      ],
      totalDurSec: math.max(1.0, estOutDur),
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 2. SMOOTH 60FPS OPTICAL FLOW / AI SLOW-MOTION (minterpolate)
  // ===========================================================================
  static Future<String> applyOpticalFlowSlowMo(
    String inputPath, {
    double speed = 0.5, // 1.0 (60fps boost), 0.5 (2x slow), 0.25 (4x slow)
    int targetFps = 60,
    bool opticalFlow = true,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final safeSp = speed.clamp(0.25, 1.0).toDouble();
    final safeFps = targetFps.clamp(30, 120);
    final dur = await _probeDur(inputPath);
    final hasAud = await FFmpegService.probeHasAudio(inputPath);
    final tag = safeSp < 0.95
        ? '_smooth_${safeSp.toStringAsFixed(2)}x_${safeFps}fps'
        : '_smooth_${safeFps}fps';
    final outPath = _buildOutPath(inputPath, tag);

    onStatus?.call(
      opticalFlow
          ? 'Rendering Optical Flow ($safeFps fps, ${safeSp}x)...'
          : 'Rendering Smooth Blend ($safeFps fps, ${safeSp}x)...',
    );

    final ptsPart = (safeSp - 1.0).abs() > 0.01
        ? 'setpts=${(1.0 / safeSp).toStringAsFixed(4)}*PTS,'
        : '';
    final interpPart = opticalFlow
        ? 'minterpolate=fps=$safeFps:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1'
        : 'minterpolate=fps=$safeFps:mi_mode=blend';
    final vf = '$ptsPart$interpPart,format=yuv420p';

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      '-vf',
      vf,
      if (hasAud && (safeSp - 1.0).abs() > 0.01) ...[
        '-af',
        FFmpegService.buildAtempoFilterChain(safeSp),
        '-c:a',
        'aac',
        '-b:a',
        '192k',
      ] else if (hasAud) ...[
        '-c:a',
        'copy',
      ] else
        '-an',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '18',
      outPath,
    ];

    await _runFfmpeg(
      args,
      totalDurSec: math.max(1.0, dur / safeSp),
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 3. VIDEO UPSCALER & LOW-LIGHT DENOISER (Crisp 1080p / 2K / 4K + hqdn3d)
  // ===========================================================================
  static Future<String> upscaleAndDenoise(
    String inputPath, {
    int targetHeight = 1080, // 1080, 1440 (2K), 2160 (4K)
    String denoiseLevel = 'medium', // 'off' | 'light' | 'medium' | 'strong'
    double sharpenStrength = 0.65, // 0.0 .. 1.5
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final dur = await _probeDur(inputPath);
    final dims = await probeDimensions(inputPath);
    final isPortrait = dims.height > dims.width;
    final outTag = targetHeight >= 2160
        ? '_4K_enhanced'
        : (targetHeight >= 1440 ? '_2K_enhanced' : '_1080p_enhanced');
    final outPath = _buildOutPath(inputPath, outTag);

    onStatus?.call('Upscaling & Denoising to ${targetHeight}p ($denoiseLevel denoise)...');

    final vfParts = <String>[];
    switch (denoiseLevel) {
      case 'light':
        vfParts.add('hqdn3d=2.0:1.5:3.0:2.5');
        break;
      case 'medium':
        vfParts.add('hqdn3d=4.0:3.0:6.0:4.5');
        break;
      case 'strong':
        vfParts.add('hqdn3d=7.0:5.5:9.0:7.0');
        break;
    }

    vfParts.add(
      isPortrait
          ? 'scale=$targetHeight:-2:flags=lanczos'
          : 'scale=-2:$targetHeight:flags=lanczos',
    );
    if (sharpenStrength > 0.05) {
      final sh = sharpenStrength.clamp(0.1, 1.8).toStringAsFixed(2);
      vfParts.add('unsharp=5:5:$sh:5:5:0.15');
    }
    vfParts.add('eq=contrast=1.04:saturation=1.06');
    vfParts.add('format=yuv420p');

    await _runFfmpeg(
      [
        '-y',
        '-i',
        inputPath,
        '-vf',
        vfParts.join(','),
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '18',
        '-c:a',
        'copy',
        outPath,
      ],
      totalDurSec: dur,
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 4. PRO SPLIT-SCREEN & PICTURE-IN-PICTURE (PIP) LAYOUTS STUDIO
  // ===========================================================================
  static Future<String> buildSplitScreenOrPip({
    required List<String> inputPaths,
    required String layoutId, // 'side_by_side' | 'top_bottom' | 'grid_3' | 'grid_4' | 'pip_cam'
    String aspectRatio = '16:9', // '16:9' | '9:16' | '1:1'
    double pipScale = 0.28,
    String pipCorner = 'bottom_right', // 'top_left' | 'top_right' | 'bottom_left' | 'bottom_right'
    bool mixAllAudio = false,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final valid = inputPaths.where((pth) => File(pth).existsSync()).toList();
    if (valid.length < 2) {
      throw Exception('Select at least 2 videos for Split-Screen / PIP.');
    }

    final int outW = aspectRatio == '9:16'
        ? 1080
        : (aspectRatio == '1:1' ? 1080 : 1920);
    final int outH = aspectRatio == '9:16'
        ? 1920
        : (aspectRatio == '1:1' ? 1080 : 1080);

    final dur = await _probeDur(valid.first);
    final outPath = _buildOutPath(valid.first, '_layout_$layoutId');
    onStatus?.call('Rendering Pro Layout ($layoutId • ${outW}x$outH)...');

    String coverScale(int idx, int w, int h, String outTag) =>
        '[$idx:v]scale=$w:$h:force_original_aspect_ratio=increase,crop=$w:$h,fps=30,format=yuv420p[$outTag]';

    final needed = layoutId == 'grid_4'
        ? math.min(4, valid.length)
        : (layoutId == 'grid_3' ? math.min(3, valid.length) : 2);
    final usedInputs = valid.take(needed).toList();
    final filters = <String>[];

    if (layoutId == 'side_by_side') {
      final halfW = (outW ~/ 2) - 2;
      filters.add('color=c=black:s=${outW}x$outH:r=30[bg]');
      filters.add(coverScale(0, halfW, outH, 'c0'));
      filters.add(coverScale(1, halfW, outH, 'c1'));
      filters.add('[bg][c0]overlay=0:0:shortest=1[m0]');
      filters.add('[m0][c1]overlay=${halfW + 4}:0:shortest=1[vout]');
    } else if (layoutId == 'top_bottom') {
      final halfH = (outH ~/ 2) - 2;
      filters.add('color=c=black:s=${outW}x$outH:r=30[bg]');
      filters.add(coverScale(0, outW, halfH, 'c0'));
      filters.add(coverScale(1, outW, halfH, 'c1'));
      filters.add('[bg][c0]overlay=0:0:shortest=1[m0]');
      filters.add('[m0][c1]overlay=0:${halfH + 4}:shortest=1[vout]');
    } else if (layoutId == 'grid_3' && usedInputs.length >= 3) {
      final leftW = ((outW * 0.60).round() ~/ 2) * 2;
      final rightW = outW - leftW - 4;
      final halfH = (outH ~/ 2) - 2;
      filters.add('color=c=black:s=${outW}x$outH:r=30[bg]');
      filters.add(coverScale(0, leftW, outH, 'c0'));
      filters.add(coverScale(1, rightW, halfH, 'c1'));
      filters.add(coverScale(2, rightW, halfH, 'c2'));
      filters.add('[bg][c0]overlay=0:0:shortest=1[m0]');
      filters.add('[m0][c1]overlay=${leftW + 4}:0:shortest=1[m1]');
      filters.add('[m1][c2]overlay=${leftW + 4}:${halfH + 4}:shortest=1[vout]');
    } else if (layoutId == 'grid_4' && usedInputs.length >= 4) {
      final halfW = (outW ~/ 2) - 2;
      final halfH = (outH ~/ 2) - 2;
      filters.add('color=c=black:s=${outW}x$outH:r=30[bg]');
      filters.add(coverScale(0, halfW, halfH, 'c0'));
      filters.add(coverScale(1, halfW, halfH, 'c1'));
      filters.add(coverScale(2, halfW, halfH, 'c2'));
      filters.add(coverScale(3, halfW, halfH, 'c3'));
      filters.add('[bg][c0]overlay=0:0:shortest=1[m0]');
      filters.add('[m0][c1]overlay=${halfW + 4}:0:shortest=1[m1]');
      filters.add('[m1][c2]overlay=0:${halfH + 4}:shortest=1[m2]');
      filters.add('[m2][c3]overlay=${halfW + 4}:${halfH + 4}:shortest=1[vout]');
    } else {
      // Facecam PIP Overlay with sleek white frame border!
      final sc = pipScale.clamp(0.16, 0.50).toDouble();
      final pipW = (((outW * sc).round()) ~/ 2) * 2;
      final pipH = (((pipW * 9 / 16).round()) ~/ 2) * 2;
      const pad = 28;
      final (int ox, int oy) = switch (pipCorner) {
        'top_left' => (pad, pad),
        'top_right' => (outW - pipW - pad - 8, pad),
        'bottom_left' => (pad, outH - pipH - pad - 8),
        _ => (outW - pipW - pad - 8, outH - pipH - pad - 8),
      };
      filters.add(coverScale(0, outW, outH, 'main'));
      filters.add(
        '[1:v]scale=$pipW:$pipH:force_original_aspect_ratio=increase,'
        'crop=$pipW:$pipH,pad=iw+8:ih+8:4:4:color=0x22D3EE,fps=30,format=yuv420p[pip]',
      );
      filters.add('[main][pip]overlay=$ox:$oy:shortest=1[vout]');
    }

    // Audio handling
    final audioChecks = await Future.wait(
      usedInputs.map((pth) => FFmpegService.probeHasAudio(pth)),
    );
    final audioIndices = <int>[];
    for (int i = 0; i < audioChecks.length; i++) {
      if (audioChecks[i]) audioIndices.add(i);
    }

    String? aMap;
    if (audioIndices.isNotEmpty) {
      if (mixAllAudio && audioIndices.length > 1) {
        final tags = [for (final i in audioIndices) '[$i:a]'];
        filters.add(
          '${tags.join()}amix=inputs=${audioIndices.length}:duration=first:normalize=0[aout]',
        );
        aMap = '[aout]';
      } else {
        aMap = '${audioIndices.first}:a';
      }
    }

    final args = <String>['-y'];
    for (final pth in usedInputs) {
      args.addAll(['-i', pth]);
    }
    args.addAll([
      '-filter_complex',
      filters.join(';'),
      '-map',
      '[vout]',
      if (aMap != null) ...['-map', aMap, '-c:a', 'aac', '-b:a', '192k'] else '-an',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '19',
      '-pix_fmt',
      'yuv420p',
      outPath,
    ]);

    await _runFfmpeg(args, totalDurSec: dur, onProgress: onProgress);
    return outPath;
  }

  // ===========================================================================
  // 5. OPTICAL MOTION TRACKING / AUTO-FOLLOW (Pure-Dart SAD Block Matcher)
  // ===========================================================================
  static Future<List<({double timeSec, double x, double y})>> analyzeMotionTrackPath(
    String inputPath, {
    required double startX, // 0..1
    required double startY, // 0..1
    double boxSize = 0.16,
    int sampleFps = 4,
    double maxDurationSec = 45.0,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    onStatus?.call('Motion Tracker: Extracting video motion frames...');
    onProgress?.call(0.10);

    final dims = await probeDimensions(inputPath);
    const int fw = 160;
    final int fh = (((fw * dims.height) / math.max(1, dims.width)).round() ~/ 2) * 2;
    final safeFh = fh.clamp(60, 320);

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-v',
      'error',
      '-t',
      maxDurationSec.toStringAsFixed(1),
      '-i',
      inputPath,
      '-vf',
      'fps=$sampleFps,scale=$fw:$safeFh:flags=fast_bilinear',
      '-f',
      'rawvideo',
      '-pix_fmt',
      'rgb24',
      'pipe:1',
    ]);
    _activeProc = proc;
    final chunks = BytesBuilder(copy: false);
    final outSub = proc.stdout.listen(chunks.add);
    final errDrain = proc.stderr.drain<void>();
    await proc.exitCode;
    await outSub.cancel();
    await errDrain;
    if (_activeProc == proc) _activeProc = null;
    if (_cancelRequested) throw Exception('Cancelled');

    final raw = chunks.takeBytes();
    final frameBytes = fw * safeFh * 3;
    final frameCount = raw.length ~/ frameBytes;
    if (frameCount < 2) {
      return [(timeSec: 0.0, x: startX, y: startY)];
    }

    onStatus?.call('Motion Tracker: Tracking object across $frameCount frames...');
    // Convert frames to fast grayscale luma buffers
    final grayFrames = List<Uint8List>.generate(frameCount, (f) {
      final g = Uint8List(fw * safeFh);
      final base = f * frameBytes;
      for (int i = 0; i < fw * safeFh; i++) {
        final o = base + i * 3;
        g[i] = ((raw[o] * 77 + raw[o + 1] * 150 + raw[o + 2] * 29) >> 8);
      }
      return g;
    });

    final patchHalf = ((math.min(fw, safeFh) * boxSize * 0.5).round()).clamp(6, 22);
    const searchRad = 12;

    double cx = (startX.clamp(0.08, 0.92) * fw).toDouble();
    double cy = (startY.clamp(0.08, 0.92) * safeFh).toDouble();

    final points = <({double timeSec, double x, double y})>[
      (timeSec: 0.0, x: cx / fw, y: cy / safeFh),
    ];

    for (int f = 1; f < frameCount; f++) {
      if (_cancelRequested) throw Exception('Cancelled');
      final prev = grayFrames[f - 1];
      final cur = grayFrames[f];

      final px0 = cx.round().clamp(patchHalf, fw - patchHalf - 1);
      final py0 = cy.round().clamp(patchHalf, safeFh - patchHalf - 1);

      int bestDx = 0;
      int bestDy = 0;
      int bestSad = 1 << 30;

      for (int dy = -searchRad; dy <= searchRad; dy += 2) {
        final ny = py0 + dy;
        if (ny < patchHalf || ny >= safeFh - patchHalf) continue;
        for (int dx = -searchRad; dx <= searchRad; dx += 2) {
          final nx = px0 + dx;
          if (nx < patchHalf || nx >= fw - patchHalf) continue;
          int sad = 0;
          for (int ky = -patchHalf; ky <= patchHalf; ky += 2) {
            final rowPrev = (py0 + ky) * fw;
            final rowCur = (ny + ky) * fw;
            for (int kx = -patchHalf; kx <= patchHalf; kx += 2) {
              sad += (prev[rowPrev + px0 + kx] - cur[rowCur + nx + kx]).abs();
            }
          }
          if (sad < bestSad) {
            bestSad = sad;
            bestDx = dx;
            bestDy = dy;
          }
        }
      }

      // Smooth damped update to prevent single-frame jitter
      final targetX = (cx + bestDx).clamp(patchHalf.toDouble(), (fw - patchHalf).toDouble()).toDouble();
      final targetY = (cy + bestDy).clamp(patchHalf.toDouble(), (safeFh - patchHalf).toDouble()).toDouble();
      cx = cx * 0.30 + targetX * 0.70;
      cy = cy * 0.30 + targetY * 0.70;

      points.add((
        timeSec: double.parse((f / sampleFps).toStringAsFixed(2)),
        x: (cx / fw).clamp(0.02, 0.98).toDouble(),
        y: (cy / safeFh).clamp(0.02, 0.98).toDouble(),
      ));

      if (f % 6 == 0) {
        onProgress?.call((0.15 + 0.85 * (f / frameCount)).clamp(0.15, 0.99).toDouble());
      }
    }

    onProgress?.call(1.0);
    return points;
  }

  // ===========================================================================
  // 6. SMART FACE / PLATE / LOGO BLUR & MOSAIC (Censor Tool)
  // ===========================================================================
  static Future<String> applyCensorRegion(
    String inputPath, {
    required String mode, // 'blur' | 'mosaic' | 'black_bar'
    required double xNorm, // center X 0..1
    required double yNorm, // center Y 0..1
    required double wNorm, // width 0.05..0.85
    required double hNorm, // height 0.05..0.85
    double strength = 0.75, // 0.2..1.0
    double? startSec,
    double? endSec,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final dur = await _probeDur(inputPath);
    final dims = await probeDimensions(inputPath);
    final outPath = _buildOutPath(inputPath, '_censor_$mode');

    final bw = (((dims.width * wNorm.clamp(0.05, 0.90)).round()) ~/ 2) * 2;
    final bh = (((dims.height * hNorm.clamp(0.05, 0.90)).round()) ~/ 2) * 2;
    final safeW = bw.clamp(16, math.max(16, dims.width)).toInt();
    final safeH = bh.clamp(16, math.max(16, dims.height)).toInt();
    final bx = ((dims.width * xNorm) - safeW * 0.5)
        .round()
        .clamp(0, math.max(0, dims.width - safeW))
        .toInt();
    final by = ((dims.height * yNorm) - safeH * 0.5)
        .round()
        .clamp(0, math.max(0, dims.height - safeH))
        .toInt();

    final hasRange = startSec != null && endSec != null && endSec > startSec;
    final enExpr = hasRange
        ? ":enable='between(t,${startSec.toStringAsFixed(2)},${endSec.toStringAsFixed(2)})'"
        : '';

    onStatus?.call('Applying Smart $mode Censor (${safeW}x$safeH)...');
    String filterComplex;
    if (mode == 'black_bar') {
      filterComplex =
          "[0:v]drawbox=x=$bx:y=$by:w=$safeW:h=$safeH:color=black@1.0:t=fill$enExpr[vout]";
    } else if (mode == 'mosaic') {
      final pixDiv = (6 + (strength.clamp(0.1, 1.0) * 18)).round().clamp(6, 26);
      final smallW = math.max(4, safeW ~/ pixDiv);
      final smallH = math.max(4, safeH ~/ pixDiv);
      filterComplex =
          '[0:v]split=2[base][reg];'
          '[reg]crop=$safeW:$safeH:$bx:$by,scale=$smallW:$smallH:flags=area,'
          'scale=$safeW:$safeH:flags=neighbor[pix];'
          '[base][pix]overlay=$bx:$by$enExpr[vout]';
    } else {
      final sigma = (8.0 + strength.clamp(0.1, 1.0) * 26.0).toStringAsFixed(1);
      filterComplex =
          '[0:v]split=2[base][reg];'
          '[reg]crop=$safeW:$safeH:$bx:$by,gblur=sigma=$sigma[blr];'
          '[base][blr]overlay=$bx:$by$enExpr[vout]';
    }

    await _runFfmpeg(
      [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        filterComplex,
        '-map',
        '[vout]',
        '-map',
        '0:a?',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '19',
        '-pix_fmt',
        'yuv420p',
        '-c:a',
        'copy',
        outPath,
      ],
      totalDurSec: dur,
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 7. PRO AUDIO MASTERING RACK (10-Band EQ + Compressor + De-Esser + -14 LUFS)
  // ===========================================================================
  static const List<int> eqBandFreqs = [
    31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
  ];

  static const List<({String id, String name, String desc, List<double> eqDb})>
      audioMasterPresets = [
    (
      id: 'youtube_podcast',
      name: 'Crystal Podcast / YouTube',
      desc: 'Warm low-end, crisp voice clarity + -14 LUFS',
      eqDb: [-4, -1, 1.5, -1.5, -0.5, 1.0, 2.5, 3.0, 2.0, 1.0],
    ),
    (
      id: 'radio_deep',
      name: 'Deep Radio Broadcast',
      desc: 'Rich cinema voice + punchy broadcast comp',
      eqDb: [2, 4.5, 3.5, 0.5, -2.0, 0.5, 2.0, 2.5, 1.5, 0.5],
    ),
    (
      id: 'vocal_presence',
      name: 'Studio Vocal Presence',
      desc: 'Cuts muddiness & boosts speech intelligibility',
      eqDb: [-6, -3, -1, -2.5, 0.0, 1.5, 3.5, 4.0, 2.5, 1.5],
    ),
    (
      id: 'music_master',
      name: 'Pro Music Master (V-Curve)',
      desc: 'Punchy bass + sparkling highs for songs/reels',
      eqDb: [3, 3.5, 2.0, 0.0, -1.0, 0.0, 1.0, 2.5, 3.0, 2.5],
    ),
    (
      id: 'bass_boost',
      name: 'Deep Cinema Bass Boost',
      desc: 'Heavy low-frequency impact without clipping',
      eqDb: [5, 6.0, 4.0, 1.5, 0.0, 0.0, 0.5, 1.0, 1.0, 0.5],
    ),
    (
      id: 'custom_eq',
      name: 'Custom 10-Band EQ',
      desc: 'Uses your exact 10-band EQ slider values',
      eqDb: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    ),
  ];

  static Future<String> masterVideoAudio(
    String inputPath, {
    required String presetId,
    List<double>? customEqBandsDb,
    bool enableCompressor = true,
    bool enableDeEsser = false,
    bool normalizeLoudness = true,
    double targetLufs = -14.0,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final hasAud = await FFmpegService.probeHasAudio(inputPath);
    if (!hasAud) throw Exception('Selected clip has no audio track to master.');
    final dur = await _probeDur(inputPath);
    final outPath = _buildOutPath(inputPath, '_mastered_$presetId');

    final preset = audioMasterPresets.firstWhere(
      (p) => p.id == presetId,
      orElse: () => audioMasterPresets.first,
    );
    final bands = (presetId == 'custom_eq' &&
            customEqBandsDb != null &&
            customEqBandsDb.length == eqBandFreqs.length)
        ? customEqBandsDb
        : preset.eqDb;

    onStatus?.call('Mastering Audio (${preset.name} • ${targetLufs.round()} LUFS)...');

    final af = <String>['highpass=f=65'];
    for (int i = 0; i < eqBandFreqs.length; i++) {
      final gain = bands[i].clamp(-12.0, 12.0).toDouble();
      if (gain.abs() >= 0.25) {
        af.add('equalizer=f=${eqBandFreqs[i]}:t=q:w=1.4:g=${gain.toStringAsFixed(1)}');
      }
    }
    if (enableDeEsser) {
      af.add('equalizer=f=6800:t=q:w=2.2:g=-3.5');
    }
    if (enableCompressor) {
      af.add('acompressor=threshold=-18dB:ratio=3.2:attack=15:release=180:makeup=2');
    }
    if (normalizeLoudness) {
      final lufs = targetLufs.clamp(-24.0, -8.0).toStringAsFixed(1);
      af.add('loudnorm=I=$lufs:TP=-1.5:LRA=11');
    }

    await _runFfmpeg(
      [
        '-y',
        '-i',
        inputPath,
        '-c:v',
        'copy',
        '-af',
        af.join(','),
        '-c:a',
        'aac',
        '-b:a',
        '256k',
        outPath,
      ],
      totalDurSec: dur,
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 8. AUTO SCENE DETECTION & SMART CUT SPLITTER
  // ===========================================================================
  static Future<List<double>> detectScenes(
    String inputPath, {
    double threshold = 0.35, // 0.15 (sensitive) .. 0.65 (major cuts only)
    double minGapSec = 0.8,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final dur = await _probeDur(inputPath);
    final thr = threshold.clamp(0.10, 0.80).toStringAsFixed(2);
    onStatus?.call('Scanning video for scene changes (sensitivity $thr)...');

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-i',
      inputPath,
      '-vf',
      "select='gt(scene,$thr)',showinfo",
      '-f',
      'null',
      '-',
    ]);
    _activeProc = proc;
    final stdoutDrain = proc.stdout.drain<void>().catchError((_) {});
    final ptsRx = RegExp(r'pts_time:(\d+(?:\.\d+)?)');
    final timeRx = RegExp(r'time=(\d+):(\d+):(\d+\.\d+)');
    final cuts = <double>[];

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
        if (line.contains('Parsed_showinfo')) {
          final pm = ptsRx.firstMatch(line);
          if (pm != null) {
            final t = double.tryParse(pm.group(1)!) ?? 0.0;
            if (t > minGapSec &&
                t < dur - 0.4 &&
                (cuts.isEmpty || (t - cuts.last) >= minGapSec)) {
              cuts.add(double.parse(t.toStringAsFixed(2)));
            }
          }
        }
        final tm = timeRx.firstMatch(line);
        if (tm != null && dur > 0.1) {
          final sec = (double.parse(tm.group(1)!) * 3600) +
              (double.parse(tm.group(2)!) * 60) +
              double.parse(tm.group(3)!);
          onProgress?.call((sec / dur).clamp(0.05, 0.98).toDouble());
        }
      }
      await proc.exitCode;
      await stdoutDrain;
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }

    onProgress?.call(1.0);
    return cuts;
  }

  // ===========================================================================
  // 9. SMART THUMBNAIL FRAME EXTRACTOR (Current Playhead OR Auto Best Frame)
  // ===========================================================================
  static Future<String> extractThumbnailBaseFrame(
    String inputPath, {
    double? atSec,
    bool autoBestFrame = false,
  }) async {
    final tempDir = await Directory.systemTemp.createTemp('ff_thumb_base_');
    final outPng = p.join(tempDir.path, 'thumb_base.png');
    final args = <String>['-y'];
    if (autoBestFrame) {
      args.addAll([
        '-i',
        inputPath,
        '-vf',
        'thumbnail=120',
        '-frames:v',
        '1',
        outPng,
      ]);
    } else {
      final t = (atSec ?? 0.0).clamp(0.0, 99999.0).toDouble();
      args.addAll([
        '-ss',
        t.toStringAsFixed(3),
        '-i',
        inputPath,
        '-frames:v',
        '1',
        outPng,
      ]);
    }
    final res = await Process.run(FFmpegService.ffmpegPath, args);
    if (res.exitCode != 0 || !File(outPng).existsSync()) {
      throw Exception('Could not extract frame from video.');
    }
    return outPng;
  }

  // ===========================================================================
  // 10. REVERSE VIDEO, BOOMERANG & SEAMLESS LOOP MAKER
  // ===========================================================================
  static Future<String> createReverseOrLoop(
    String inputPath, {
    required String mode, // 'reverse' | 'boomerang' | 'seamless_loop'
    bool includeAudio = true,
    int loopCount = 2, // 1..6 for boomerang / seamless loop
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final dur = await _probeDur(inputPath);
    final hasAud = includeAudio && await FFmpegService.probeHasAudio(inputPath);
    final outPath = _buildOutPath(inputPath, '_$mode');

    if (mode == 'reverse') {
      onStatus?.call('Reversing video${hasAud ? " + audio" : ""}...');
      await _runFfmpeg(
        [
          '-y',
          '-i',
          inputPath,
          '-vf',
          'reverse,format=yuv420p',
          if (hasAud) ...['-af', 'areverse', '-c:a', 'aac', '-b:a', '192k'] else '-an',
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '19',
          outPath,
        ],
        totalDurSec: dur,
        onProgress: onProgress,
      );
      return outPath;
    }

    if (mode == 'boomerang') {
      final reps = loopCount.clamp(1, 6);
      onStatus?.call('Creating Boomerang bounce ($reps cycles)...');
      final fc = StringBuffer();
      fc.write('[0:v]split=2[vf][vr0];[vr0]reverse[vr];');
      fc.write('[vf][vr]concat=n=2:v=1:a=0');
      if (reps > 1) {
        fc.write(',split=$reps');
        for (int i = 0; i < reps; i++) {
          fc.write('[b$i]');
        }
        fc.write(';');
        for (int i = 0; i < reps; i++) {
          fc.write('[b$i]');
        }
        fc.write('concat=n=$reps:v=1:a=0,format=yuv420p[vout]');
      } else {
        fc.write(',format=yuv420p[vout]');
      }

      await _runFfmpeg(
        [
          '-y',
          '-i',
          inputPath,
          '-filter_complex',
          fc.toString(),
          '-map',
          '[vout]',
          '-an',
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '19',
          outPath,
        ],
        totalDurSec: dur * 2.0 * reps,
        onProgress: onProgress,
      );
      return outPath;
    }

    // Seamless crossfaded loop (invisible loop seam!)
    final reps = loopCount.clamp(2, 6);
    final xfadeDur = math.min(0.6, dur * 0.22).clamp(0.15, 0.6).toDouble();
    onStatus?.call('Building Seamless Loop ($reps cycles)...');

    final filters = <String>[];
    filters.add(
      '[0:v]fps=30,format=yuv420p,split=$reps${List.generate(reps, (i) => '[s$i]').join()}',
    );
    String prev = 's0';
    double offset = math.max(0.1, dur - xfadeDur);
    for (int i = 1; i < reps; i++) {
      final outTag = (i == reps - 1) ? 'vout' : 'xf$i';
      filters.add(
        '[$prev][s$i]xfade=transition=fade:duration=${xfadeDur.toStringAsFixed(2)}:offset=${offset.toStringAsFixed(2)}[$outTag]',
      );
      prev = outTag;
      offset += math.max(0.1, dur - xfadeDur);
    }

    await _runFfmpeg(
      [
        '-y',
        '-i',
        inputPath,
        '-filter_complex',
        filters.join(';'),
        '-map',
        '[vout]',
        '-an',
        '-c:v',
        'libx264',
        '-preset',
        'veryfast',
        '-crf',
        '19',
        '-pix_fmt',
        'yuv420p',
        outPath,
      ],
      totalDurSec: dur * reps,
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 11. PRO PROXY MEDIA WORKFLOW (Zero-Lag Editing for Heavy 4K Videos)
  // ===========================================================================
  static Directory get proxyCacheDir {
    final appData = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(appData, 'FFmpegStudioPro', 'proxies'));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static Future<String> generateProxyVideo(
    String originalPath, {
    int proxyHeight = 540, // 480, 540, 720
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final stat = File(originalPath).statSync();
    final key =
        '${originalPath.toLowerCase()}|${stat.size}|${stat.modified.millisecondsSinceEpoch}|$proxyHeight'
            .hashCode
            .abs();
    final proxyPath = p.join(proxyCacheDir.path, 'proxy_${proxyHeight}p_$key.mp4');
    if (File(proxyPath).existsSync() && File(proxyPath).lengthSync() > 20000) {
      onProgress?.call(1.0);
      return proxyPath;
    }

    final dur = await _probeDur(originalPath);
    final dims = await probeDimensions(originalPath);
    final isPortrait = dims.height > dims.width;
    final scale = isPortrait
        ? 'scale=$proxyHeight:-2:flags=fast_bilinear'
        : 'scale=-2:$proxyHeight:flags=fast_bilinear';

    onStatus?.call('Creating fast ${proxyHeight}p Proxy for ${p.basename(originalPath)}...');
    await _runFfmpeg(
      [
        '-y',
        '-i',
        originalPath,
        '-vf',
        '$scale,format=yuv420p',
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-crf',
        '24',
        '-g',
        '15',
        '-c:a',
        'aac',
        '-b:a',
        '128k',
        proxyPath,
      ],
      totalDurSec: dur,
      onProgress: onProgress,
    );
    return proxyPath;
  }

  static int clearProxyCache() {
    int deleted = 0;
    try {
      for (final f in proxyCacheDir.listSync().whereType<File>()) {
        try {
          f.deleteSync();
          deleted++;
        } catch (_) {}
      }
    } catch (_) {}
    return deleted;
  }

  // ===========================================================================
  // 12. SMART AUTO-CHAPTERS & YOUTUBE DESCRIPTION GENERATOR
  // ===========================================================================
  static String _fmtYtTime(double sec) {
    final s = sec.clamp(0.0, 359999.0).round();
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }

  static String generateYoutubeChaptersAndDescription({
    required List<TimelineMarker> markers,
    required List<CaptionItem> captions,
    required List<VideoClipItem> clips,
    required String projectTitle,
  }) {
    final chapters = <({double sec, String title})>[];

    // Priority 1: User Markers
    if (markers.isNotEmpty) {
      final sorted = List<TimelineMarker>.from(markers)
        ..sort((a, b) => a.timeSec.compareTo(b.timeSec));
      if (sorted.first.timeSec > 1.0) {
        chapters.add((sec: 0.0, title: 'Intro'));
      }
      for (final m in sorted) {
        final lbl = m.label.trim().isEmpty ? 'Chapter' : m.label.trim();
        chapters.add((sec: m.timeSec, title: lbl));
      }
    }
    // Priority 2: V1 Clips (when 2+ clips exist)
    else if (clips.length >= 2) {
      final sorted = List<VideoClipItem>.from(clips)
        ..sort((a, b) => a.startSec.compareTo(b.startSec));
      for (int i = 0; i < sorted.length; i++) {
        final c = sorted[i];
        final clean = p
            .basenameWithoutExtension(c.name)
            .replaceAll(RegExp(r'[_\-]+'), ' ')
            .trim();
        chapters.add((
          sec: i == 0 ? 0.0 : c.startSec,
          title: clean.isEmpty ? 'Part ${i + 1}' : clean,
        ));
      }
    }
    // Priority 3: Captions grouped every ~25 seconds
    else if (captions.isNotEmpty) {
      chapters.add((sec: 0.0, title: 'Intro'));
      double lastT = 0.0;
      for (final cap in captions) {
        if (cap.startSec - lastT >= 22.0) {
          final words = cap.text
              .replaceAll('\n', ' ')
              .trim()
              .split(RegExp(r'\s+'))
              .take(5)
              .join(' ');
          if (words.isNotEmpty) {
            chapters.add((sec: cap.startSec, title: words));
            lastT = cap.startSec;
          }
        }
      }
    } else {
      chapters.add((sec: 0.0, title: 'Intro'));
    }

    final buf = StringBuffer();
    final cleanTitle = projectTitle.trim().isEmpty ? 'My Video' : projectTitle.trim();
    buf.writeln('🎬 $cleanTitle');
    buf.writeln();
    buf.writeln('📌 Chapters / Timestamps:');
    for (final ch in chapters) {
      buf.writeln('${_fmtYtTime(ch.sec)} ${ch.title}');
    }
    buf.writeln();
    buf.writeln('✨ Edited with FFmpeg Studio Pro');
    buf.writeln('🔔 Don\'t forget to Like, Share & Subscribe!');
    buf.writeln();
    buf.writeln('#video #youtube #editing #reels #shorts');
    return buf.toString();
  }
}
