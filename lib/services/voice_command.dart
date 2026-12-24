import 'dart:convert';
import 'dart:io';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Records the user's microphone with FFmpeg, then Gemini transcribes it cleanly
/// in Urdu script (never Hindi/Devanagari) or English.
class VoiceCommand {
  Process? _proc;
  String? _activePath;
  bool get recording => _proc != null;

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

  /// Picks the best real microphone (avoids Stereo Mix / virtual loopback if another exists).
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

  Future<void> start({String? preferredMic}) async {
    if (_proc != null) await cancel();
    final mics = await listMicrophones();
    final mic = (preferredMic != null && mics.contains(preferredMic))
        ? preferredMic
        : _pickBestMic(mics);
    if (mic == null) {
      throw Exception('کوئی مائیکروفون نہیں ملا (No microphone found)');
    }
    final path =
        '${Directory.systemTemp.path}/agent_voice_${DateTime.now().millisecondsSinceEpoch}.wav';
    _activePath = path;
    _proc = await Process.start(
      FFmpegService.ffmpegPath,
      [
        '-y',
        '-f',
        'dshow',
        '-i',
        'audio=$mic',
        '-t',
        '60',
        '-ac',
        '1',
        '-ar',
        '16000',
        '-c:a',
        'pcm_s16le',
        path,
      ],
    );
    _proc!.stderr.drain<void>();
    _proc!.stdout.drain<void>();
  }

  Future<void> cancel() async {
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
    _cleanupFile();
  }

  void _cleanupFile() {
    final path = _activePath;
    _activePath = null;
    if (path != null) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  Future<String> stop() async {
    final p = _proc;
    final path = _activePath;
    _proc = null;
    if (p == null || path == null) return '';

    try {
      p.stdin.write('q');
      await p.stdin.flush();
    } catch (_) {}
    try {
      await p.exitCode.timeout(const Duration(seconds: 4));
    } catch (_) {
      try {
        p.kill();
      } catch (_) {}
    }

    final file = File(path);
    try {
      if (!file.existsSync() || await file.length() < 1200) {
        throw Exception('آواز ریکارڈ نہیں ہو سکی، دوبارہ بولیں');
      }
      final bytes = await file.readAsBytes();
      final text = await AiToolsService.agentGemini({
        'contents': [
          {
            'parts': [
              {
                'text':
                    'Transcribe this spoken video-editing command accurately.\n'
                        'RULES:\n'
                        '1. If spoken in Urdu, ALWAYS write in Urdu script (اردو رسم الخط / Nastaliq Arabic letters). NEVER use Hindi/Devanagari script!\n'
                        '2. Technical video terms or numbers (like 9:16, 1080p, C1, LUT, MP4, zoom, reel) can stay in English/digits.\n'
                        '3. Return ONLY the clean transcribed text, no quotes or extra explanation.'
              },
              {
                'inlineData': {
                  'mimeType': 'audio/wav',
                  'data': base64Encode(bytes),
                }
              },
            ]
          }
        ],
        'generationConfig': {'temperature': 0.0},
      });
      return text.trim();
    } finally {
      _cleanupFile();
    }
  }
}
