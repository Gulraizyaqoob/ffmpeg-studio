import 'dart:convert';
import 'dart:io';
import 'ai_tools_service.dart';
import 'ffmpeg_service.dart';

/// Records the first microphone with FFmpeg, then Gemini turns speech into text.
class VoiceCommand {
  Process? _proc;
  final _path = '${Directory.systemTemp.path}/agent_voice.wav';
  bool get recording => _proc != null;

  Future<void> start() async {
    final list = await Process.run(FFmpegService.ffmpegPath,
        ['-hide_banner', '-list_devices', 'true', '-f', 'dshow', '-i', 'dummy'],
        stderrEncoding: utf8);
    final mic = RegExp(r'"([^"]+)" \(audio\)').firstMatch('${list.stderr}')?[1];
    if (mic == null) throw Exception('No microphone found');
    _proc = await Process.start(FFmpegService.ffmpegPath,
        ['-y', '-f', 'dshow', '-i', 'audio=$mic', '-t', '60', '-ac', '1', '-ar', '16000', _path]);
    _proc!.stderr.drain<void>();
    _proc!.stdout.drain<void>();
  }

  Future<String> stop() async {
    _proc!.stdin.write('q');
    await _proc!.exitCode;
    _proc = null;
    final client = HttpClient();
    try {
      final req = await client.postUrl(Uri.https('generativelanguage.googleapis.com',
          '/v1beta/models/gemini-2.5-flash:generateContent',
          {'key': AiToolsService.geminiApiKey.trim()}));
      req.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
      req.add(utf8.encode(jsonEncode({
        'contents': [{'parts': [
          {'text': 'Transcribe this spoken editing command (Urdu or English). Text only.'},
          {'inlineData': {'mimeType': 'audio/wav', 'data': base64Encode(await File(_path).readAsBytes())}},
        ]}]
      })));
      final res = await req.close().timeout(const Duration(seconds: 60));
      final body = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) throw Exception('Gemini error ${res.statusCode}');
      return '${jsonDecode(body)['candidates'][0]['content']['parts'][0]['text']}'.trim();
    } finally {
      client.close();
    }
  }
}
