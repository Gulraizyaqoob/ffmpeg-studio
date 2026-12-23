import 'dart:convert';
import 'dart:io';

/// Once a day, reads the app's UI labels from GitHub so the agent knows new features.
class FeatureNotes {
  static const _base =
      'https://raw.githubusercontent.com/Gulraizyaqoob/ffmpeg-studio/HEAD/lib/';
  static const _files = [
    'screens/home_screen.dart',
    'widgets/image_editor_studio.dart',
    'widgets/ai_tools_tab.dart',
    'widgets/properties_panel.dart',
    'widgets/timeline_panel.dart',
    'widgets/multicam_studio_dialog.dart',
    'widgets/hyperframes_card.dart',
    'widgets/sfx_studio_card.dart',
    'widgets/offline_ai_studio_card.dart',
  ];

  static Future<String> load() async {
    final cache = File('${Directory.systemTemp.path}/ffmpeg_studio_features.txt');
    if (cache.existsSync() &&
        DateTime.now().difference(cache.lastModifiedSync()).inHours < 24) {
      return cache.readAsStringSync();
    }
    final label = RegExp(
        r'''(?:Text\(|tooltip:|label:|title:)\s*['"]([^'"$\n]{4,50})['"]''');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    final out = StringBuffer();
    try {
      for (final f in _files) {
        final req = await client.getUrl(Uri.parse('$_base$f'));
        final res = await req.close().timeout(const Duration(seconds: 30));
        if (res.statusCode != 200) continue;
        final src = await res.transform(utf8.decoder).join();
        final found = label.allMatches(src).map((m) => m[1]!).toSet().take(250);
        out.writeln('$f: ${found.join(' | ')}');
      }
      if (out.isNotEmpty) cache.writeAsStringSync(out.toString());
    } catch (_) {
      if (cache.existsSync()) return cache.readAsStringSync();
    } finally {
      client.close(force: true);
    }
    return out.toString();
  }
}
