import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Live streaming microphone dictation with FFmpeg segment capture + fast Gemini Flash.
/// Streams partial text into the input field every ~2.5s as the user speaks,
/// and supports 1-click "Send while recording" without pressing Stop first.
class VoiceCommand {
  Process? _proc;
  Directory? _sessionDir;
  Timer? _pollTimer;
  String _lang = 'ur';
  String _basePrefix = '';
  final List<String> _spokenParts = [];
  final List<File> _pendingFiles = [];
  final Set<String> _queuedPaths = {};
  Future<void>? _workerFuture;
  bool _stopping = false;
  void Function(String liveText)? _onLiveText;

  bool get recording => _proc != null && !_stopping;

  /// Lists available DirectShow audio input devices on Windows.
  static Future<List<String>> listMicrophones() async {
    final list = await Process.run(
      FFmpegService.ffmpegPath,
      ['-hide_banner', '-list_devices', 'true', '-f', 'dshow', '-i', 'dummy'],
      stderrEncoding: utf8,
    );
    final raw = '${list.stderr}';
    final mics = <String>[];
    for (final m in RegExp(r'"([^"]+)" \(audio\)').allMatches(raw)) {
      final name = m[1]?.trim();
      if (name != null && name.isNotEmpty) mics.add(name);
    }
    return mics;
  }

  static String? _pickBestMic(List<String> mics) {
    if (mics.isEmpty) return null;
    for (final m in mics) {
      final l = m.toLowerCase();
      if (!l.contains('stereo mix') &&
          !l.contains('virtual') &&
          !l.contains('cable output') &&
          !l.contains('what u hear')) {
        return m;
      }
    }
    return mics.first;
  }

  String _composeFullText() {
    final spoken = _spokenParts.where((s) => s.trim().isNotEmpty).join(' ').trim();
    if (_basePrefix.isEmpty) return spoken;
    if (spoken.isEmpty) return _basePrefix;
    return '$_basePrefix $spoken';
  }

  /// Starts continuous live dictation. Calls [onLiveText] as each spoken phrase arrives.
  Future<void> start({
    String lang = 'ur',
    String initialText = '',
    String? preferredMic,
    void Function(String liveText)? onLiveText,
  }) async {
    if (_proc != null) await cancel();
    final mics = await listMicrophones();
    final mic = (preferredMic != null && mics.contains(preferredMic))
        ? preferredMic
        : _pickBestMic(mics);
    if (mic == null) {
      throw Exception(lang == 'en'
          ? 'No microphone found on this computer.'
          : 'کوئی مائیکروفون نہیں ملا');
    }

    _lang = lang;
    _basePrefix = initialText.trim();
    _spokenParts.clear();
    _pendingFiles.clear();
    _queuedPaths.clear();
    _stopping = false;
    _onLiveText = onLiveText;

    final dir = await Directory(
      '${Directory.systemTemp.path}/agent_voice_live_${DateTime.now().millisecondsSinceEpoch}',
    ).create(recursive: true);
    _sessionDir = dir;

    _proc = await Process.start(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-f',
        'dshow',
        '-i',
        'audio=$mic',
        '-t',
        '180',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-c:a',
        'pcm_s16le',
        '-f',
        'segment',
        '-segment_time',
        '2.4',
        '-reset_timestamps',
        '1',
        '${dir.path}/chunk_%04d.wav',
      ],
    );
    _proc!.stderr.drain<void>();
    _proc!.stdout.drain<void>();

    _pollTimer = Timer.periodic(const Duration(milliseconds: 350), (_) {
      _collectCompletedChunks(includeLast: false);
    });
  }

  void _collectCompletedChunks({required bool includeLast}) {
    final dir = _sessionDir;
    if (dir == null || !dir.existsSync()) return;
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.wav'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) return;

    final limit = includeLast ? files.length : files.length - 1;
    for (var i = 0; i < limit; i++) {
      final f = files[i];
      if (_queuedPaths.add(f.path)) {
        _pendingFiles.add(f);
      }
    }
    if (_pendingFiles.isNotEmpty && _workerFuture == null) {
      _workerFuture = _drainQueue();
    }
  }

  Future<void> _drainQueue() async {
    try {
      while (_pendingFiles.isNotEmpty) {
        final f = _pendingFiles.removeAt(0);
        try {
          if (!f.existsSync()) continue;
          final bytes = await f.readAsBytes();
          if (!_hasSpeechEnergyPcm16(bytes)) continue;
          final chunkText = await _transcribeChunk(bytes);
          if (chunkText.isNotEmpty) {
            _spokenParts.add(chunkText);
            _onLiveText?.call(_composeFullText());
          }
        } catch (_) {
          // Ignore transient chunk error during live streaming so dictation continues smoothly.
        }
      }
    } finally {
      _workerFuture = null;
      if (_pendingFiles.isNotEmpty) {
        _workerFuture = _drainQueue();
      }
    }
  }

  /// Fast 0ms pure-Dart PCM16 energy gate so room silence never triggers API calls.
  static bool _hasSpeechEnergyPcm16(Uint8List wavBytes) {
    if (wavBytes.length < 1600) return false; // < ~0.05s
    const headerOffset = 44;
    final bd = ByteData.sublistView(wavBytes);
    var sumSq = 0.0;
    var peak = 0;
    var samples = 0;
    for (var pos = headerOffset; pos + 1 < wavBytes.length; pos += 4) {
      final s = bd.getInt16(pos, Endian.little).abs();
      if (s > peak) peak = s;
      sumSq += s * s;
      samples++;
    }
    if (samples == 0) return false;
    final rms = math.sqrt(sumSq / samples);
    return rms > 175.0 || peak > 1100;
  }

  Future<String> _transcribeChunk(Uint8List wavBytes) async {
    final contextTail = _spokenParts.isEmpty
        ? ''
        : 'Previous words spoken just before this clip: "${_spokenParts.last}" (do NOT repeat previous words; transcribe ONLY new words in this audio clip).';
    final langRule = _lang == 'en'
        ? 'Write in clean English (if the speaker speaks Urdu, you may write English or Urdu script, NEVER Hindi/Devanagari).'
        : 'If spoken in Urdu, ALWAYS write in Urdu script (اردو رسم الخط / Nastaliq Arabic letters). NEVER use Hindi or Devanagari script! Technical terms (9:16, C1, B-Roll, PNG, Ken Burns, LUT, MP4) may stay in English.';

    final raw = await AiToolsService.agentGemini({
      'contents': [
        {
          'parts': [
            {
              'text': 'Transcribe this short live voice-dictation audio clip for a video editor.\n'
                  '$langRule\n'
                  '$contextTail\n'
                  'If the clip has ONLY silence, breathing, or background noise with no clear words, return an empty string "".\n'
                  'Output ONLY the transcribed words, no quotes or extra text.'
            },
            {
              'inlineData': {
                'mimeType': 'audio/wav',
                'data': base64Encode(wavBytes),
              }
            },
          ]
        }
      ],
      'generationConfig': {'temperature': 0.0},
    });
    final cleaned = raw.trim().replaceAll(RegExp(r'^["\s]+|["\s]+$'), '');
    if (cleaned == '""' || cleaned == "''") return '';
    return cleaned;
  }

  Future<void> cancel() async {
    _stopping = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _onLiveText = null;
    _pendingFiles.clear();
    final p = _proc;
    _proc = null;
    if (p != null) {
      try {
        p.stdin.write('q');
        await p.stdin.flush();
      } catch (_) {}
      try {
        await p.exitCode.timeout(const Duration(seconds: 2));
      } catch (_) {
        try {
          p.kill();
        } catch (_) {}
      }
    }
    _cleanupDir();
    _stopping = false;
  }

  /// Stops recording, flushes and transcribes the final tail audio chunk,
  /// and returns the complete dictated text (ready for immediate 1-click Send!).
  Future<String> stop() async {
    final p = _proc;
    if (p == null) return _composeFullText();
    _stopping = true;
    _pollTimer?.cancel();
    _pollTimer = null;
    _proc = null;

    try {
      p.stdin.write('q');
      await p.stdin.flush();
    } catch (_) {}
    try {
      await p.exitCode.timeout(const Duration(seconds: 3));
    } catch (_) {
      try {
        p.kill();
      } catch (_) {}
    }

    try {
      _collectCompletedChunks(includeLast: true);
      while (_workerFuture != null) {
        await _workerFuture;
      }
      final finalText = _composeFullText();
      _onLiveText?.call(finalText);
      return finalText;
    } finally {
      _onLiveText = null;
      _cleanupDir();
      _stopping = false;
    }
  }

  void _cleanupDir() {
    final dir = _sessionDir;
    _sessionDir = null;
    if (dir != null) {
      try {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }
}
