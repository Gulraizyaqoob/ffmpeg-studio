import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path/path.dart' as p;
import 'ffmpeg_service.dart';

/// Unified Pro Audio Studio Engine powering all Audio Tab features:
/// 1) Voice Changer & Cinematic Voice FX (10 Presets)
/// 2) Reverb, Echo & Room Acoustics (Mosque Hall, Concert, Studio, Canyon, Slapback, Cave)
/// 3) AI Vocal/Music Stem Splitter (delegates to OfflineAiService UVR MDX-Net ONNX!)
/// 4) Built-In Royalty-Free BGM & Ambient Pad Generator (8 Copyright-Free Styles)
/// 5) Direct Windows Microphone Live Voiceover Recorder (FFmpeg dshow)
/// 6) Independent Pitch (-12..+12 st) & Tempo (0.5x..2.0x) Shifter
/// 7) Pro Audio Fade-In/Out & Smooth Crossfade Joiner
/// 8) Auto Beat Marker & Rhythm Detector (delegates to OfflineAiService)
/// 9) Podcast Auto-Leveler (dynaudnorm), De-Breath Gate & Silence Tightener
/// 10) Stereo Pan, Viral 8D Rotating Audio & Wide 3D Surround
class AudioStudioService {
  static bool _cancelRequested = false;
  static Process? _activeProc;
  static Process? _micRecProc;
  static String? _micRecOutPath;

  static bool get isCancelRequested => _cancelRequested;
  static bool get isRecordingMic => _micRecProc != null;

  static void cancelActiveTask() {
    _cancelRequested = true;
    try {
      _activeProc?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _activeProc = null;
  }

  static void _resetCancel() {
    _cancelRequested = false;
  }

  static bool _isAudioFile(String path) {
    final ext = p.extension(path).toLowerCase();
    return const {'.mp3', '.wav', '.m4a', '.aac', '.ogg', '.flac', '.opus', '.wma'}
        .contains(ext);
  }

  static Future<Directory> _audioStudioDir() async {
    final home = Platform.environment['USERPROFILE'] ?? Directory.systemTemp.path;
    return Directory(p.join(home, 'Downloads', 'ffmpeg_studio_audio'))
        .create(recursive: true);
  }

  static Future<String> _buildOutPath(
    String inputPath,
    String suffix, {
    String? forceExt,
  }) async {
    final isAud = _isAudioFile(inputPath);
    final ext = forceExt ?? (isAud ? '.wav' : '.mp4');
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
        throw Exception('FFmpeg audio error ($code): $shortErr');
      }
    } finally {
      if (_activeProc == proc) _activeProc = null;
    }
  }

  /// Applies any FFmpeg audio filter chain [afChain] to either an Audio file OR a Video file (lossless `-c:v copy`!).
  static Future<String> _applyAudioFilterToMedia(
    String inputPath, {
    required String afChain,
    required String suffix,
    void Function(double prog)? onProgress,
  }) async {
    final hasAud = await FFmpegService.probeHasAudio(inputPath);
    if (!hasAud) {
      throw Exception('Selected media has no audio track.');
    }
    final dur = await _probeDur(inputPath);
    final isAud = _isAudioFile(inputPath);
    final outPath = await _buildOutPath(inputPath, suffix);

    final args = <String>[
      '-y',
      '-i',
      inputPath,
      if (!isAud) ...['-c:v', 'copy'],
      '-af',
      afChain,
      if (isAud) ...['-c:a', 'pcm_s16le', '-ar', '44100', '-ac', '2']
      else ...['-c:a', 'aac', '-b:a', '256k'],
      outPath,
    ];
    await _runFfmpeg(args, totalDurSec: dur, onProgress: onProgress);
    return outPath;
  }

  /// Builds a clean pitch-shift filter without changing speed (semitones: -12 .. +12).
  static String _buildPitchShiftChain(double semitones) {
    final st = semitones.clamp(-12.0, 12.0).toDouble();
    if (st.abs() < 0.05) return 'anull';
    final factor = math.pow(2.0, st / 12.0).toDouble();
    final newRate = (44100.0 * factor).round().clamp(11025, 176400);
    final tempoComp = (1.0 / factor).clamp(0.25, 4.0).toDouble();
    final atempo = FFmpegService.buildAtempoFilterChain(tempoComp);
    return 'aresample=44100,asetrate=$newRate,aresample=44100,$atempo';
  }

  // ===========================================================================
  // 1. VOICE CHANGER & CINEMATIC VOICE FX (10 Presets)
  // ===========================================================================
  static const List<({String id, String name, String desc})> voiceChangerPresets = [
    (id: 'deep_narrator', name: 'Deep Cinema Narrator', desc: 'Rich trailer/documentary bass voice'),
    (id: 'male_to_female', name: 'Male -> Female', desc: 'Natural higher feminine pitch'),
    (id: 'female_to_male', name: 'Female -> Male', desc: 'Warm deeper masculine tone'),
    (id: 'chipmunk', name: 'Cartoon / Chipmunk', desc: 'Fun high-pitched squeaky voice'),
    (id: 'robot', name: 'Sci-Fi Robot', desc: 'Metallic robotic cyborg modulation'),
    (id: 'demon', name: 'Horror / Demon', desc: 'Ultra-deep dark echoing voice'),
    (id: 'telephone', name: 'Old Telephone', desc: 'Classic narrow-band phone call FX'),
    (id: 'walkie_talkie', name: 'Police Walkie-Talkie', desc: 'Crisp radio dispatch voice'),
    (id: 'megaphone', name: 'Megaphone / PA', desc: 'Loud street bullhorn announcement'),
    (id: 'anonymous', name: 'Anonymous Disguise', desc: 'Deep masked witness voice'),
  ];

  static Future<String> applyVoiceChanger(
    String inputPath, {
    required String presetId,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final pr = voiceChangerPresets.firstWhere(
      (e) => e.id == presetId,
      orElse: () => voiceChangerPresets.first,
    );
    onStatus?.call('Applying Voice FX: ${pr.name}...');

    final String af;
    switch (pr.id) {
      case 'deep_narrator':
        af = '${_buildPitchShiftChain(-3.2)},bass=g=5:f=110,treble=g=2:f=4000,'
            'acompressor=threshold=-16dB:ratio=3:attack=15:release=180';
        break;
      case 'male_to_female':
        af = '${_buildPitchShiftChain(4.5)},highpass=f=130,equalizer=f=3200:t=q:w=1.4:g=2.5';
        break;
      case 'female_to_male':
        af = '${_buildPitchShiftChain(-4.5)},bass=g=4:f=120,equalizer=f=240:t=q:w=1.2:g=2.0';
        break;
      case 'chipmunk':
        af = '${_buildPitchShiftChain(7.0)},highpass=f=180';
        break;
      case 'robot':
        af = 'aresample=44100,flanger=delay=5:depth=4:regen=55:width=80:speed=4.5,'
            'aecho=0.8:0.88:18|36:0.45|0.3,highpass=f=220,lowpass=f=4200';
        break;
      case 'demon':
        af = '${_buildPitchShiftChain(-6.5)},bass=g=7:f=95,'
            'aecho=0.8:0.85:55|110:0.45|0.3,acompressor=threshold=-18dB:ratio=4';
        break;
      case 'telephone':
        af = 'highpass=f=320,lowpass=f=3100,acompressor=threshold=-20dB:ratio=6:makeup=4,'
            'equalizer=f=1400:t=q:w=1.5:g=4';
        break;
      case 'walkie_talkie':
        af = 'highpass=f=520,lowpass=f=2400,acompressor=threshold=-22dB:ratio=8:makeup=5,'
            'acrusher=level_in=1:level_out=1:bits=10:mode=log:aa=1';
        break;
      case 'megaphone':
        af = 'highpass=f=600,lowpass=f=3600,equalizer=f=1800:t=q:w=1.2:g=7,'
            'acompressor=threshold=-20dB:ratio=7:makeup=4,aecho=0.8:0.8:35:0.25';
        break;
      case 'anonymous':
      default:
        af = '${_buildPitchShiftChain(-5.2)},flanger=delay=2:depth=2:speed=1.8,'
            'lowpass=f=3400,acompressor=threshold=-18dB:ratio=4';
        break;
    }

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: af,
      suffix: '_voice_${pr.id}',
      onProgress: onProgress,
    );
  }

  // ===========================================================================
  // 2. REVERB, ECHO & ROOM ACOUSTICS STUDIO (Mosque Hall, Concert, Studio, Canyon)
  // ===========================================================================
  static const List<({String id, String name, String desc})> reverbPresets = [
    (id: 'mosque_hall', name: 'Mosque / Tilawat Hall', desc: 'Lush spiritual Islamic hall reverb'),
    (id: 'concert_hall', name: 'Grand Concert Hall', desc: 'Wide symphonic warm reverb'),
    (id: 'studio_room', name: 'Warm Studio Room', desc: 'Subtle natural indoor depth'),
    (id: 'canyon_echo', name: 'Mountain Canyon Echo', desc: 'Repeating dramatic open echo'),
    (id: 'slapback', name: 'Vintage Slapback Delay', desc: 'Punchy short retro vocal delay'),
    (id: 'dreamy_cave', name: 'Dreamy Ethereal Cave', desc: 'Deep atmospheric floating reverb'),
  ];

  static Future<String> applyReverbOrEcho(
    String inputPath, {
    required String presetId,
    double wetMix = 0.55, // 0.15 .. 1.0
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final pr = reverbPresets.firstWhere(
      (e) => e.id == presetId,
      orElse: () => reverbPresets.first,
    );
    final w = wetMix.clamp(0.15, 1.0).toDouble();
    onStatus?.call('Applying Acoustics: ${pr.name}...');

    String dec(double base) => (base * w).clamp(0.05, 0.85).toStringAsFixed(2);
    final String af;
    switch (pr.id) {
      case 'mosque_hall':
        af = 'aecho=0.82:0.88:55|115|195|310:${dec(0.55)}|${dec(0.42)}|${dec(0.30)}|${dec(0.18)},'
            'equalizer=f=320:t=q:w=1.2:g=1.5';
        break;
      case 'concert_hall':
        af = 'aecho=0.8:0.88:65|135|240|380:${dec(0.52)}|${dec(0.38)}|${dec(0.25)}|${dec(0.15)}';
        break;
      case 'studio_room':
        af = 'aecho=0.88:0.9:22|48:${dec(0.32)}|${dec(0.18)}';
        break;
      case 'canyon_echo':
        af = 'aecho=0.8:0.85:260|520|780:${dec(0.60)}|${dec(0.38)}|${dec(0.22)}';
        break;
      case 'slapback':
        af = 'aecho=0.85:0.9:115:${dec(0.52)}';
        break;
      case 'dreamy_cave':
      default:
        af = 'aecho=0.78:0.9:90|190|330|510:${dec(0.62)}|${dec(0.48)}|${dec(0.34)}|${dec(0.22)},'
            'lowpass=f=6500';
        break;
    }

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: af,
      suffix: '_reverb_${pr.id}',
      onProgress: onProgress,
    );
  }

  // ===========================================================================
  // 4. BUILT-IN ROYALTY-FREE BGM & AMBIENT GENERATOR (8 Zero-Copyright Styles)
  // ===========================================================================
  static const List<({String id, String name, String desc})> bgmPresets = [
    (id: 'islamic_pad', name: 'Islamic Nasheed Vocal Pad', desc: 'Warm vocal-hum drone (no instruments)'),
    (id: 'cinematic_drone', name: 'Cinematic Documentary Bed', desc: 'Deep warm film atmosphere'),
    (id: 'lofi_chill', name: 'Lo-Fi Chill Warm Chords', desc: 'Relaxing study / vlog warm pad'),
    (id: 'corporate_tech', name: 'Corporate / Tech Pulse', desc: 'Clean upbeat explainer background'),
    (id: 'news_bed', name: 'Breaking News Tension', desc: 'Subtle broadcast rhythm pulse'),
    (id: 'rain_ambience', name: 'Soft Rain on Window', desc: 'Calming natural rainfall ambience'),
    (id: 'ocean_waves', name: 'Calm Ocean Waves', desc: 'Rhythmic gentle coastal surf'),
    (id: 'night_wind', name: 'Cinematic Night Breeze', desc: 'Atmospheric open-sky ambient wind'),
  ];

  static Future<String> generateBuiltInBgm({
    required String presetId,
    double durationSec = 20.0,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final pr = bgmPresets.firstWhere(
      (e) => e.id == presetId,
      orElse: () => bgmPresets.first,
    );
    final dur = durationSec.clamp(5.0, 300.0).toDouble();
    final dir = await _audioStudioDir();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(dir.path, 'bgm_${pr.id}_${dur.round()}s_$stamp.wav');
    final fadeOutStart = math.max(0.5, dur - 2.0).toStringAsFixed(2);
    final dStr = dur.toStringAsFixed(2);

    onStatus?.call('Generating Copyright-Free BGM: ${pr.name} (${dur.round()}s)...');

    final String srcFilter;
    final String postFilter;
    switch (pr.id) {
      case 'islamic_pad':
        srcFilter =
            'aevalsrc=(0.24*sin(2*PI*146.83*t)+0.18*sin(2*PI*220*t)+0.14*sin(2*PI*293.66*t)+0.09*sin(2*PI*349.23*t))*(0.72+0.28*sin(2*PI*0.14*t)):s=44100:d=$dStr';
        postFilter =
            'lowpass=f=950,aecho=0.8:0.9:80|165|270:0.45|0.32|0.20,volume=0.55,afade=t=in:d=1.8,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'cinematic_drone':
        srcFilter =
            'aevalsrc=(0.28*sin(2*PI*65.41*t)+0.20*sin(2*PI*130.81*t)+0.15*sin(2*PI*196.0*t)+0.08*sin(2*PI*246.94*t))*(0.7+0.3*sin(2*PI*0.18*t)):s=44100:d=$dStr';
        postFilter =
            'lowpass=f=750,aecho=0.8:0.88:95|210:0.42|0.28,volume=0.55,afade=t=in:d=2.0,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'lofi_chill':
        srcFilter =
            'aevalsrc=(0.22*sin(2*PI*261.63*t)+0.17*sin(2*PI*329.63*t)+0.15*sin(2*PI*392.0*t)+0.12*sin(2*PI*493.88*t))*(0.62+0.38*sin(2*PI*0.45*t)):s=44100:d=$dStr';
        postFilter =
            'lowpass=f=1200,aecho=0.8:0.85:110|220:0.35|0.22,volume=0.45,afade=t=in:d=1.5,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'corporate_tech':
        srcFilter =
            'aevalsrc=(0.22*sin(2*PI*220*t)+0.16*sin(2*PI*277.18*t)+0.14*sin(2*PI*329.63*t)+0.10*sin(2*PI*440*t))*(0.55+0.45*abs(sin(2*PI*1.0*t))):s=44100:d=$dStr';
        postFilter =
            'lowpass=f=1800,aecho=0.8:0.85:125:0.30,volume=0.42,afade=t=in:d=1.2,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'news_bed':
        srcFilter =
            'aevalsrc=(0.28*sin(2*PI*110*t)+0.15*sin(2*PI*164.81*t))*(0.45+0.55*pow(abs(sin(2*PI*2.0*t)),3)):s=44100:d=$dStr';
        postFilter =
            'bandpass=f=450:width_type=h:w=700,aecho=0.8:0.85:120:0.28,volume=0.52,afade=t=in:d=1.0,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'rain_ambience':
        srcFilter = 'anoisesrc=d=$dStr:c=pink:r=44100:a=0.35';
        postFilter =
            'bandpass=f=1100:width_type=h:w=1800,lowpass=f=3200,volume=0.55,afade=t=in:d=1.5,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'ocean_waves':
        srcFilter = 'anoisesrc=d=$dStr:c=brown:r=44100:a=0.45';
        postFilter =
            'lowpass=f=900,tremolo=f=0.14:d=0.65,volume=0.65,afade=t=in:d=2.0,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
      case 'night_wind':
      default:
        srcFilter = 'anoisesrc=d=$dStr:c=pink:r=44100:a=0.30';
        postFilter =
            'bandpass=f=420:width_type=h:w=360,tremolo=f=0.22:d=0.55,aecho=0.8:0.85:180:0.30,volume=0.55,afade=t=in:d=2.0,afade=t=out:st=$fadeOutStart:d=2.0';
        break;
    }

    await _runFfmpeg(
      [
        '-y',
        '-f',
        'lavfi',
        '-i',
        srcFilter,
        '-af',
        postFilter,
        '-ac',
        '2',
        '-ar',
        '44100',
        outPath,
      ],
      totalDurSec: dur,
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 5. DIRECT WINDOWS MICROPHONE VOICEOVER RECORDER (FFmpeg DirectShow dshow)
  // ===========================================================================
  static Future<List<String>> listWindowsMicrophones() async {
    try {
      final res = await Process.run(
        FFmpegService.ffmpegPath,
        ['-list_devices', 'true', '-f', 'dshow', '-i', 'dummy'],
      );
      final err = res.stderr.toString();
      final mics = <String>[];
      final audioLineRx = RegExp(r'"([^"]+)"\s*\(audio\)', caseSensitive: false);
      for (final m in audioLineRx.allMatches(err)) {
        final name = m.group(1)?.trim() ?? '';
        if (name.isNotEmpty && !mics.contains(name)) {
          mics.add(name);
        }
      }
      // Fallback for older FFmpeg dshow listing format under "DirectShow audio devices"
      if (mics.isEmpty) {
        bool inAudio = false;
        final qRx = RegExp(r'"([^"]+)"');
        for (final line in err.split('\n')) {
          if (line.contains('DirectShow audio devices')) {
            inAudio = true;
            continue;
          }
          if (line.contains('DirectShow video devices')) {
            inAudio = false;
            continue;
          }
          if (inAudio && !line.contains('Alternative name')) {
            final qm = qRx.firstMatch(line);
            final name = qm?.group(1)?.trim() ?? '';
            if (name.isNotEmpty && !mics.contains(name)) {
              mics.add(name);
            }
          }
        }
      }
      return mics;
    } catch (_) {
      return const [];
    }
  }

  static Future<String> startMicRecording({required String deviceName}) async {
    if (_micRecProc != null) {
      await stopMicRecording();
    }
    final dir = await _audioStudioDir();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(dir.path, 'mic_voiceover_$stamp.wav');

    final proc = await Process.start(FFmpegService.ffmpegPath, [
      '-y',
      '-f',
      'dshow',
      '-i',
      'audio=$deviceName',
      '-ac',
      '2',
      '-ar',
      '44100',
      '-c:a',
      'pcm_s16le',
      outPath,
    ]);
    // Drain stdout/stderr so buffers never fill during long recordings
    proc.stdout.drain<void>().catchError((_) {});
    proc.stderr.drain<void>().catchError((_) {});
    _micRecProc = proc;
    _micRecOutPath = outPath;
    return outPath;
  }

  static Future<String?> stopMicRecording() async {
    final proc = _micRecProc;
    final outPath = _micRecOutPath;
    _micRecProc = null;
    _micRecOutPath = null;
    if (proc == null) return null;

    try {
      // Send clean 'q' to FFmpeg stdin so WAV header is finalized properly!
      proc.stdin.writeln('q');
      await proc.stdin.flush();
      await proc.exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      try {
        proc.kill(ProcessSignal.sigterm);
        await proc.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {
        try {
          proc.kill(ProcessSignal.sigkill);
        } catch (_) {}
      }
    }

    if (outPath != null &&
        File(outPath).existsSync() &&
        File(outPath).lengthSync() > 4000) {
      return outPath;
    }
    return null;
  }

  // ===========================================================================
  // 6. INDEPENDENT PITCH (-12..+12 ST) & TEMPO (0.5x..2.0x) SHIFTER
  // ===========================================================================
  static Future<String> applyPitchAndTempo(
    String inputPath, {
    double semitones = 0.0, // -12 .. +12
    double tempo = 1.0, // 0.5 .. 2.0
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final st = semitones.clamp(-12.0, 12.0).toDouble();
    final sp = tempo.clamp(0.5, 2.0).toDouble();
    if (st.abs() < 0.05 && (sp - 1.0).abs() < 0.01) {
      throw Exception('Adjust Pitch or Tempo slider first.');
    }

    onStatus?.call(
      'Shifting Pitch (${st >= 0 ? "+" : ""}${st.toStringAsFixed(1)} st) & Tempo (${sp.toStringAsFixed(2)}x)...',
    );
    final parts = <String>[];
    if (st.abs() >= 0.05) {
      parts.add(_buildPitchShiftChain(st));
    }
    if ((sp - 1.0).abs() >= 0.01) {
      parts.add(FFmpegService.buildAtempoFilterChain(sp));
    }

    final isAud = _isAudioFile(inputPath);
    if (!isAud && (sp - 1.0).abs() >= 0.01) {
      // If tempo changed on a video, sync video speed too so A/V stays locked!
      final dur = await _probeDur(inputPath);
      final outPath = await _buildOutPath(inputPath, '_pitch_tempo');
      await _runFfmpeg(
        [
          '-y',
          '-i',
          inputPath,
          '-vf',
          'setpts=${(1.0 / sp).toStringAsFixed(4)}*PTS,fps=30',
          '-af',
          parts.join(','),
          '-c:v',
          'libx264',
          '-preset',
          'veryfast',
          '-crf',
          '19',
          '-pix_fmt',
          'yuv420p',
          '-c:a',
          'aac',
          '-b:a',
          '256k',
          outPath,
        ],
        totalDurSec: math.max(1.0, dur / sp),
        onProgress: onProgress,
      );
      return outPath;
    }

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: parts.join(','),
      suffix: '_pitch_${st.round()}st',
      onProgress: onProgress,
    );
  }

  // ===========================================================================
  // 7. PRO AUDIO FADE-IN / FADE-OUT & SMOOTH CROSSFADE JOINER
  // ===========================================================================
  static Future<String> applyAudioFades(
    String inputPath, {
    double fadeInSec = 1.0,
    double fadeOutSec = 1.5,
    String curve = 'tri', // 'tri' (Linear) | 'qsin' (Smooth Sine) | 'exp' (Exponential)
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final dur = await _probeDur(inputPath);
    final fi = fadeInSec.clamp(0.0, dur * 0.45).toDouble();
    final fo = fadeOutSec.clamp(0.0, dur * 0.45).toDouble();
    if (fi < 0.05 && fo < 0.05) {
      throw Exception('Set Fade-In or Fade-Out > 0s.');
    }
    onStatus?.call('Applying Smooth Audio Fades (In ${fi.toStringAsFixed(1)}s / Out ${fo.toStringAsFixed(1)}s)...');

    final parts = <String>[];
    if (fi >= 0.05) {
      parts.add('afade=t=in:st=0:d=${fi.toStringAsFixed(2)}:curve=$curve');
    }
    if (fo >= 0.05) {
      final stOut = math.max(0.0, dur - fo).toStringAsFixed(2);
      parts.add('afade=t=out:st=$stOut:d=${fo.toStringAsFixed(2)}:curve=$curve');
    }

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: parts.join(','),
      suffix: '_faded',
      onProgress: onProgress,
    );
  }

  static Future<String> crossfadeTwoAudioFiles(
    String audioA,
    String audioB, {
    double crossfadeSec = 3.0,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final durA = await _probeDur(audioA);
    final durB = await _probeDur(audioB);
    final cf = crossfadeSec
        .clamp(0.3, math.max<double>(0.5, math.min(durA, durB) * 0.45))
        .toDouble();
    final dir = await _audioStudioDir();
    final stamp = DateTime.now().millisecondsSinceEpoch % 1000000;
    final outPath = p.join(dir.path, 'crossfade_mix_$stamp.wav');

    onStatus?.call('Joining audio tracks with ${cf.toStringAsFixed(1)}s smooth crossfade...');
    await _runFfmpeg(
      [
        '-y',
        '-i',
        audioA,
        '-i',
        audioB,
        '-filter_complex',
        '[0:a]aformat=sample_rates=44100:channel_layouts=stereo[a0];'
            '[1:a]aformat=sample_rates=44100:channel_layouts=stereo[a1];'
            '[a0][a1]acrossfade=d=${cf.toStringAsFixed(2)}:c1=qsin:c2=qsin[aout]',
        '-map',
        '[aout]',
        '-c:a',
        'pcm_s16le',
        outPath,
      ],
      totalDurSec: math.max(1.0, durA + durB - cf),
      onProgress: onProgress,
    );
    return outPath;
  }

  // ===========================================================================
  // 9. PODCAST AUTO-LEVELER, DE-BREATH GATE & SILENCE TIGHTENER
  // ===========================================================================
  static Future<String> applyPodcastAutoLeveler(
    String inputPath, {
    bool autoLevel = true,
    bool deBreathGate = true,
    bool trimDeadAir = false,
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    onStatus?.call('Running Podcast Auto-Leveler & Broadcast Polish...');
    final af = <String>['highpass=f=75'];
    if (deBreathGate) {
      // Soft noise gate to suppress low-level mouth breaths & room noise between words
      af.add('agate=threshold=0.015:ratio=2.5:attack=12:release=140');
    }
    if (autoLevel) {
      // Dynamic broadcast speech leveler (evens out quiet & loud speakers automatically!)
      af.add('dynaudnorm=f=220:g=15:p=0.90:m=10:r=0.9');
    }
    if (trimDeadAir && _isAudioFile(inputPath)) {
      // Tightens long >0.8s silences in standalone audio tracks cleanly
      af.add(
        'silenceremove=stop_periods=-1:stop_duration=0.8:stop_threshold=-38dB',
      );
    }
    af.add('loudnorm=I=-14:TP=-1.5:LRA=11');

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: af.join(','),
      suffix: '_podcast_leveled',
      onProgress: onProgress,
    );
  }

  // ===========================================================================
  // 10. STEREO PAN, VIRAL 8D ROTATING AUDIO & 3D SURROUND WIDENER
  // ===========================================================================
  static Future<String> applyStereoAnd8dAudio(
    String inputPath, {
    required String mode, // '8d_rotate' | 'pan' | 'wide_3d'
    double panValue = 0.0, // -1.0 (Left) .. +1.0 (Right)
    double rotateSpeedHz = 0.18, // 0.08 .. 0.60 Hz for 8D Audio
    double stereoWidth = 1.8, // 1.0 .. 2.8 for Wide 3D
    void Function(double prog)? onProgress,
    void Function(String msg)? onStatus,
  }) async {
    _resetCancel();
    final String af;
    final String tag;
    if (mode == '8d_rotate') {
      final hz = rotateSpeedHz.clamp(0.06, 0.80).toStringAsFixed(2);
      onStatus?.call('Rendering Viral 8D Rotating Headphone Audio ($hz Hz)...');
      af = 'aformat=sample_rates=44100:channel_layouts=stereo,'
          'apulsator=hz=$hz:amount=1.0:mode=sine,'
          'aecho=0.85:0.88:32|64:0.28|0.16';
      tag = '_8d_audio';
    } else if (mode == 'wide_3d') {
      final w = stereoWidth.clamp(1.0, 2.8).toStringAsFixed(2);
      onStatus?.call('Applying 3D Wide Stereo Surround (${w}x)...');
      af = 'aformat=sample_rates=44100:channel_layouts=stereo,extrastereo=m=$w';
      tag = '_wide_3d';
    } else {
      final pVal = panValue.clamp(-1.0, 1.0).toStringAsFixed(2);
      onStatus?.call('Applying Stereo Pan ($pVal)...');
      af = 'aformat=sample_rates=44100:channel_layouts=stereo,'
          'stereotools=balance_out=$pVal';
      tag = '_panned';
    }

    return _applyAudioFilterToMedia(
      inputPath,
      afChain: af,
      suffix: tag,
      onProgress: onProgress,
    );
  }
}
