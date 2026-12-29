import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'ffmpeg_service.dart';

class PiperVoice {
  final String id;
  final String name;
  final String language;
  final String quality;
  final String downloadPath;

  const PiperVoice({
    required this.id,
    required this.name,
    required this.language,
    required this.quality,
    required this.downloadPath,
  });

  String get locale => id.split('-').first;
  String get modelFileName => '$id.onnx';
  String get jsonFileName => '$id.onnx.json';
  String get modelUrl =>
      'https://huggingface.co/rhasspy/piper-voices/resolve/main/'
      '$downloadPath/$modelFileName';
  String get jsonUrl =>
      'https://huggingface.co/rhasspy/piper-voices/resolve/main/'
      '$downloadPath/$jsonFileName';
}

class PiperTtsService {
  PiperTtsService._();

  static const voices = <PiperVoice>[
    PiperVoice(
      id: 'en_US-lessac-low',
      name: 'Lessac',
      language: 'English (US)',
      quality: 'Low',
      downloadPath: 'en/en_US/lessac/low',
    ),
    PiperVoice(
      id: 'en_US-lessac-medium',
      name: 'Lessac',
      language: 'English (US)',
      quality: 'Medium',
      downloadPath: 'en/en_US/lessac/medium',
    ),
    PiperVoice(
      id: 'en_US-amy-medium',
      name: 'Amy',
      language: 'English (US)',
      quality: 'Medium',
      downloadPath: 'en/en_US/amy/medium',
    ),
    PiperVoice(
      id: 'en_US-ryan-high',
      name: 'Ryan',
      language: 'English (US)',
      quality: 'High',
      downloadPath: 'en/en_US/ryan/high',
    ),
    PiperVoice(
      id: 'en_GB-alan-medium',
      name: 'Alan',
      language: 'English (UK)',
      quality: 'Medium',
      downloadPath: 'en/en_GB/alan/medium',
    ),
    PiperVoice(
      id: 'en_GB-jenny_dioco-medium',
      name: 'Jenny Dioco',
      language: 'English (UK)',
      quality: 'Medium',
      downloadPath: 'en/en_GB/jenny_dioco/medium',
    ),
    PiperVoice(
      id: 'de_DE-thorsten-medium',
      name: 'Thorsten',
      language: 'German',
      quality: 'Medium',
      downloadPath: 'de/de_DE/thorsten/medium',
    ),
    PiperVoice(
      id: 'fr_FR-siwis-medium',
      name: 'Siwis',
      language: 'French',
      quality: 'Medium',
      downloadPath: 'fr/fr_FR/siwis/medium',
    ),
    PiperVoice(
      id: 'it_IT-paola-medium',
      name: 'Paola',
      language: 'Italian',
      quality: 'Medium',
      downloadPath: 'it/it_IT/paola/medium',
    ),
    PiperVoice(
      id: 'pl_PL-darkman-medium',
      name: 'Darkman',
      language: 'Polish',
      quality: 'Medium',
      downloadPath: 'pl/pl_PL/darkman/medium',
    ),
    PiperVoice(
      id: 'es_ES-sharvard-medium',
      name: 'Sharvard',
      language: 'Spanish (Spain)',
      quality: 'Medium',
      downloadPath: 'es/es_ES/sharvard/medium',
    ),
  ];

  static const _releaseApi =
      'https://api.github.com/repos/rhasspy/piper/releases/latest';
  static const _configName = 'runtime_path.json';
  static Process? _activeProcess;
  static HttpClient? _activeClient;
  static bool _cancelRequested = false;

  static String get supportDirectory {
    final appData = Platform.environment['LOCALAPPDATA']?.trim();
    if (Platform.isWindows && appData != null && appData.isNotEmpty) {
      return p.join(appData, 'ffmpeg_studio', 'piper');
    }
    final home = Platform.environment['HOME']?.trim() ??
        Platform.environment['USERPROFILE']?.trim();
    if (home == null || home.isEmpty) {
      throw StateError('Could not resolve a user-writable Piper support folder.');
    }
    return p.join(home, '.local', 'share', 'ffmpeg_studio', 'piper');
  }

  static String get voicesDirectory => p.join(supportDirectory, 'voices');
  static String get runtimeDirectory => p.join(supportDirectory, 'runtime');

  static Future<void> prepareStorage() async {
    await Directory(supportDirectory).create(recursive: true);
    await Directory(voicesDirectory).create(recursive: true);
    await Directory(runtimeDirectory).create(recursive: true);
  }

  static List<PiperVoice> get catalog => voices;

  static List<PiperVoice> voicesForLanguage(String languageCode) {
    final code = languageCode.trim().toLowerCase();
    return voices.where((voice) {
      final localeCode = voice.locale.split('_').first.toLowerCase();
      return code.isEmpty ||
          code == localeCode ||
          code == voice.language.toLowerCase();
    }).toList();
  }

  static Future<List<PiperVoice>> installedVoices() async {
    await prepareStorage();
    final installed = <PiperVoice>[];
    await for (final entity in Directory(voicesDirectory).list(recursive: true)) {
      if (entity is! File || !entity.path.toLowerCase().endsWith('.onnx')) {
        continue;
      }
      final jsonFile = File('${entity.path}.json');
      if (!await jsonFile.exists() || await entity.length() < 1024) continue;
      final baseName = p.basenameWithoutExtension(entity.path);
      final known = voices.where((voice) => voice.id == baseName);
      if (known.isNotEmpty) {
        installed.add(known.first);
      } else {
        installed.add(PiperVoice(
          id: baseName,
          name: baseName,
          language: 'Imported local voice',
          quality: 'Custom',
          downloadPath: '',
        ));
      }
    }
    installed.sort((a, b) => a.name.compareTo(b.name));
    return installed;
  }

  static Future<String> voiceModelPath(String voiceId) async {
    await prepareStorage();
    final voiceDirectory = Directory(voicesDirectory);
    await for (final entity in voiceDirectory.list(recursive: true)) {
      if (entity is File &&
          p.basename(entity.path) == '$voiceId.onnx' &&
          await File('${entity.path}.json').exists()) {
        return entity.path;
      }
    }
    throw FileSystemException(
      'Piper voice "$voiceId" is not installed. Download or import it first.',
      p.join(voicesDirectory, '$voiceId.onnx'),
    );
  }

  static Future<void> downloadVoice(
    PiperVoice voice, {
    void Function(String message, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    await prepareStorage();
    final targetDir = Directory(p.join(voicesDirectory, voice.id));
    await targetDir.create(recursive: true);
    final modelPath = p.join(targetDir.path, voice.modelFileName);
    final jsonPath = p.join(targetDir.path, voice.jsonFileName);
    final modelTemp = '$modelPath.part';
    final jsonTemp = '$jsonPath.part';
    final client = _newClient();
    _activeClient = client;

    try {
      await _download(
        client: client,
        url: voice.modelUrl,
        path: modelTemp,
        label: 'Downloading ${voice.name} voice model',
        progressStart: 0,
        progressEnd: 0.88,
        onProgress: onProgress,
      );
      await _download(
        client: client,
        url: voice.jsonUrl,
        path: jsonTemp,
        label: 'Downloading ${voice.name} voice configuration',
        progressStart: 0.88,
        progressEnd: 0.99,
        onProgress: onProgress,
      );
      final config = jsonDecode(await File(jsonTemp).readAsString(encoding: utf8));
      if (config is! Map<String, dynamic>) {
        throw const FormatException('Piper voice JSON must contain an object.');
      }
      _checkCancelled();
      final modelFile = File(modelPath);
      final configFile = File(jsonPath);
      if (await modelFile.exists()) await modelFile.delete();
      if (await configFile.exists()) await configFile.delete();
      await File(modelTemp).rename(modelPath);
      await File(jsonTemp).rename(jsonPath);
      onProgress?.call('${voice.name} (${voice.quality}) is ready.', 1);
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) _activeClient = null;
      for (final path in [modelTemp, jsonTemp]) {
        final file = File(path);
        if (await file.exists()) await file.delete();
      }
    }
  }

  static Future<PiperVoice> importVoice(
    String modelPath, {
    String? displayName,
  }) async {
    await prepareStorage();
    final source = File(modelPath);
    if (!await source.exists() || p.extension(modelPath).toLowerCase() != '.onnx') {
      throw FileSystemException('Select a Piper .onnx voice model.', modelPath);
    }
    final sourceJson = File('$modelPath.json');
    if (!await sourceJson.exists()) {
      throw FileSystemException(
        'The matching voice configuration was not found: ${p.basename(modelPath)}.json',
        sourceJson.path,
      );
    }
    final config = jsonDecode(await sourceJson.readAsString(encoding: utf8));
    if (config is! Map<String, dynamic>) {
      throw const FormatException('Piper voice JSON must contain an object.');
    }
    final id = _safeVoiceId(p.basenameWithoutExtension(modelPath));
    if (id.isEmpty) throw ArgumentError('The selected voice filename is invalid.');
    final targetDir = Directory(p.join(voicesDirectory, id));
    await targetDir.create(recursive: true);
    final targetModel = File(p.join(targetDir.path, '$id.onnx'));
    await source.copy(targetModel.path);
    await sourceJson.copy('${targetModel.path}.json');
    return PiperVoice(
      id: id,
      name: displayName?.trim().isNotEmpty == true
          ? displayName!.trim()
          : id,
      language: 'Imported local voice',
      quality: 'Custom',
      downloadPath: '',
    );
  }

  static Future<String?> findRuntime() async {
    await prepareStorage();
    final configFile = File(p.join(supportDirectory, _configName));
    if (await configFile.exists()) {
      try {
        final config = jsonDecode(await configFile.readAsString(encoding: utf8));
        final configured = config is Map ? config['path']?.toString() : null;
        if (configured != null && await File(configured).exists()) {
          return configured;
        }
      } on FormatException {
        await configFile.delete();
      }
    }

    final local = await _findInDirectory(runtimeDirectory);
    if (local != null) return local;

    final pathValue = Platform.environment['PATH'] ?? '';
    for (final directory in pathValue.split(Platform.isWindows ? ';' : ':')) {
      if (directory.trim().isEmpty) continue;
      final candidate = File(p.join(directory.trim(), 'piper.exe'));
      if (await candidate.exists()) return candidate.path;
    }
    return null;
  }

  static Future<void> setRuntimePath(String path) async {
    final file = File(path);
    if (!await file.exists() ||
        (Platform.isWindows &&
            p.basename(path).toLowerCase() != 'piper.exe') ||
        (!Platform.isWindows && p.basename(path) != 'piper')) {
      throw FileSystemException('Select the Piper executable.', path);
    }
    await prepareStorage();
    final selectedRuntimeDirectory =
        Directory(p.join(runtimeDirectory, 'custom'));
    await selectedRuntimeDirectory.create(recursive: true);
    final selectedExe =
        File(p.join(selectedRuntimeDirectory.path, p.basename(file.path)));
    if (!p.equals(file.absolute.path, selectedExe.absolute.path)) {
      await file.copy(selectedExe.path);
    }
    await for (final sibling in file.parent.list(followLinks: false)) {
      if (sibling is File &&
          p.extension(sibling.path).toLowerCase() == '.dll') {
        final target =
            File(p.join(selectedRuntimeDirectory.path, p.basename(sibling.path)));
        if (!p.equals(sibling.absolute.path, target.absolute.path)) {
          await sibling.copy(target.path);
        }
      } else if (sibling is Directory &&
          p.basename(sibling.path).toLowerCase() == 'espeak-ng-data') {
        final targetData =
            Directory(p.join(selectedRuntimeDirectory.path, 'espeak-ng-data'));
        await _copyDirectoryContents(sibling.path, targetData.path);
      }
    }
    final configFile = File(p.join(supportDirectory, _configName));
    await configFile.parent.create(recursive: true);
    await configFile.writeAsString(
      const JsonEncoder.withIndent('  ')
          .convert({'path': selectedExe.absolute.path}),
      encoding: utf8,
      flush: true,
    );
  }

  static Future<void> installRuntime({
    void Function(String message, double progress)? onProgress,
  }) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('The official Piper runtime installer is for Windows.');
    }
    _cancelRequested = false;
    await prepareStorage();
    final tempDir = await Directory(supportDirectory).createTemp('runtime_install_');
    final zipPath = p.join(tempDir.path, 'piper_windows_amd64.zip');
    final extractionPath = p.join(tempDir.path, 'extracted');
    await Directory(extractionPath).create(recursive: true);
    final client = _newClient();
    _activeClient = client;

    try {
      onProgress?.call('Checking the official Piper Windows release...', 0.02);
      final apiResponse = await client
          .getUrl(Uri.parse(_releaseApi))
          .then((request) {
        request.headers.set(HttpHeaders.userAgentHeader, 'ffmpeg_studio');
        request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
        return request.close();
      })
          .timeout(const Duration(seconds: 30));
      if (apiResponse.statusCode != HttpStatus.ok) {
        throw HttpException(
          'Could not check the official Piper release (HTTP ${apiResponse.statusCode}).',
          uri: Uri.parse(_releaseApi),
        );
      }
      final release = jsonDecode(await utf8.decoder.bind(apiResponse).join());
      final assets = release is Map ? release['assets'] : null;
      if (assets is! List) {
        throw const FormatException('The Piper release did not include an asset list.');
      }
      final asset = assets.cast<Object?>().whereType<Map>().firstWhere(
            (entry) =>
                entry['name']?.toString().toLowerCase() ==
                'piper_windows_amd64.zip',
            orElse: () => const {},
          );
      final downloadUrl = asset['browser_download_url']?.toString();
      if (downloadUrl == null || downloadUrl.isEmpty) {
        throw StateError('The official Piper release has no Windows x64 ZIP asset.');
      }

      await _download(
        client: client,
        url: downloadUrl,
        path: zipPath,
        label: 'Downloading official Piper runtime',
        progressStart: 0.03,
        progressEnd: 0.72,
        onProgress: onProgress,
      );
      _checkCancelled();
      onProgress?.call('Safely extracting Piper runtime...', 0.74);
      await _extractZipSafely(zipPath, extractionPath);
      _checkCancelled();
      final executable = await _findInDirectory(extractionPath);
      if (executable == null) {
        throw StateError('The downloaded Piper archive did not contain piper.exe.');
      }
      final relativeExecutable =
          p.relative(executable, from: extractionPath);
      final targetDirectory = Directory(runtimeDirectory);
      await targetDirectory.create(recursive: true);
      await _copyDirectoryContents(extractionPath, targetDirectory.path);
      final installedExe = p.join(runtimeDirectory, relativeExecutable);
      if (!await File(installedExe).exists()) {
        throw StateError('Piper runtime installation did not produce piper.exe.');
      }
      final configFile = File(p.join(supportDirectory, _configName));
      await configFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert({'path': ''}),
        encoding: utf8,
        flush: true,
      );
      onProgress?.call('Piper runtime is installed.', 1);
    } finally {
      client.close(force: true);
      if (identical(_activeClient, client)) _activeClient = null;
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    }
  }

  static Future<String> synthesize({
    required String text,
    required String voiceId,
    String? outputDir,
    double lengthScale = 1.0,
    double noiseScale = 0.667,
    double sentenceSilence = 0.2,
    Duration chunkTimeout = const Duration(minutes: 3),
    void Function(String message, double progress)? onProgress,
  }) async {
    _cancelRequested = false;
    final cleanText = text.trim();
    if (cleanText.isEmpty) throw ArgumentError('Enter text for Piper voiceover.');
    final runtime = await findRuntime();
    if (runtime == null) {
      throw StateError(
        'Piper runtime was not found. Install Piper or locate piper.exe in Voice Manager.',
      );
    }
    final modelPath = await voiceModelPath(voiceId);
    final safeLength = lengthScale.clamp(0.5, 2.0).toDouble();
    final safeNoise = noiseScale.clamp(0.0, 1.5).toDouble();
    final safeSilence = sentenceSilence.clamp(0.0, 2.0).toDouble();
    final chunks = _splitSentences(cleanText);
    final destination = outputDir ?? p.join(supportDirectory, 'voiceovers');
    await Directory(destination).create(recursive: true);
    final workDir = await Directory(supportDirectory)
        .createTemp('synthesis_${DateTime.now().millisecondsSinceEpoch}_');
    final outPath = p.join(
      destination,
      'piper_${_safeVoiceId(voiceId)}_${DateTime.now().millisecondsSinceEpoch}.wav',
    );
    final chunkPaths = <String>[];

    try {
      for (var index = 0; index < chunks.length; index++) {
        _checkCancelled();
        onProgress?.call(
          'Piper synthesis ${index + 1}/${chunks.length} ($voiceId)...',
          (index / chunks.length).clamp(0.0, 0.95).toDouble(),
        );
        final chunkPath = p.join(
          workDir.path,
          'chunk_${index.toString().padLeft(4, '0')}.wav',
        );
        await _synthesizeChunk(
          executable: runtime,
          modelPath: modelPath,
          text: chunks[index],
          outputPath: chunkPath,
          lengthScale: safeLength,
          noiseScale: safeNoise,
          sentenceSilence: safeSilence,
          timeout: chunkTimeout,
        );
        chunkPaths.add(chunkPath);
      }
      _checkCancelled();
      onProgress?.call('Joining Piper voiceover chunks...', 0.96);
      await _concatenateChunks(chunkPaths, outPath);
      if (!await File(outPath).exists() || await File(outPath).length() < 128) {
        throw StateError('FFmpeg did not create the Piper voiceover WAV.');
      }
      onProgress?.call('Piper voiceover saved.', 1);
      return outPath;
    } catch (_) {
      final output = File(outPath);
      if (await output.exists()) await output.delete();
      rethrow;
    } finally {
      if (await workDir.exists()) await workDir.delete(recursive: true);
    }
  }

  static void cancel() {
    _cancelRequested = true;
    _activeClient?.close(force: true);
    _activeProcess?.kill();
  }

  static Future<void> _synthesizeChunk({
    required String executable,
    required String modelPath,
    required String text,
    required String outputPath,
    required double lengthScale,
    required double noiseScale,
    required double sentenceSilence,
    required Duration timeout,
  }) async {
    _checkCancelled();
    final process = await Process.start(executable, [
      '--model',
      modelPath,
      '--output_file',
      outputPath,
      '--length_scale',
      lengthScale.toStringAsFixed(3),
      '--noise_scale',
      noiseScale.toStringAsFixed(3),
      '--sentence_silence',
      sentenceSilence.toStringAsFixed(3),
    ]);
    _activeProcess = process;
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stdoutFuture = process.stdout.drain<void>();
    try {
      process.stdin.add(utf8.encode(text));
      await process.stdin.close();
      final exitCode =
          await process.exitCode.timeout(timeout, onTimeout: () {
        process.kill();
        throw TimeoutException('Piper synthesis exceeded ${timeout.inMinutes} minutes.');
      });
      final results = await Future.wait([stderrFuture, stdoutFuture]);
      _checkCancelled();
      if (exitCode != 0) {
        throw ProcessException(
          executable,
          const [],
          'Piper failed to synthesize a script chunk: ${results.first}',
          exitCode,
        );
      }
      final output = File(outputPath);
      if (!await output.exists() || await output.length() < 128) {
        throw StateError('Piper exited without creating a usable WAV chunk.');
      }
    } finally {
      if (identical(_activeProcess, process)) _activeProcess = null;
    }
  }

  static Future<void> _concatenateChunks(
    List<String> chunkPaths,
    String outputPath,
  ) async {
    if (chunkPaths.isEmpty) throw StateError('Piper produced no audio chunks.');
    _checkCancelled();
    final listFile = File('${p.withoutExtension(outputPath)}_concat.txt');
    await listFile.parent.create(recursive: true);
    await listFile.writeAsString(
      'ffconcat version 1.0\n${chunkPaths.map((path) {
        final escaped = p.absolute(path)
            .replaceAll('\\', '/')
            .replaceAll("'", "'\\''");
        return "file '$escaped'";
      }).join('\n')}\n',
      encoding: utf8,
      flush: true,
    );
    try {
      final process = await Process.start(FFmpegService.ffmpegPath, [
        '-y',
        '-f',
        'concat',
        '-safe',
        '0',
        '-i',
        listFile.path,
        '-c:a',
        'pcm_s16le',
        outputPath,
      ]);
      _activeProcess = process;
      final stderrFuture = process.stderr
          .transform(const Utf8Decoder(allowMalformed: true))
          .join();
      final stdoutFuture = process.stdout.drain<void>();
      final exitCode = await process.exitCode.timeout(
        const Duration(minutes: 5),
        onTimeout: () {
          process.kill();
          throw TimeoutException('FFmpeg took too long to join Piper audio.');
        },
      );
      final results = await Future.wait([stderrFuture, stdoutFuture]);
      _checkCancelled();
      if (exitCode != 0) {
        throw ProcessException(
          FFmpegService.ffmpegPath,
          const ['-f', 'concat'],
          'Could not concatenate Piper WAV chunks: ${results.first}',
          exitCode,
        );
      }
    } finally {
      _activeProcess = null;
      if (await listFile.exists()) await listFile.delete();
    }
  }

  static Future<void> _download({
    required HttpClient client,
    required String url,
    required String path,
    required String label,
    required double progressStart,
    required double progressEnd,
    void Function(String message, double progress)? onProgress,
  }) async {
    await File(path).parent.create(recursive: true);
    final file = File(path);
    if (await file.exists()) await file.delete();
    final request = await client.getUrl(Uri.parse(url)).timeout(
          const Duration(seconds: 35),
        );
    request.headers.set(HttpHeaders.userAgentHeader, 'ffmpeg_studio');
    final response = await request.close().timeout(const Duration(minutes: 2));
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException(
        '$label failed (HTTP ${response.statusCode}).',
        uri: Uri.parse(url),
      );
    }
    final sink = file.openWrite();
    var received = 0;
    var lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);
    try {
      await for (final bytes in response) {
        _checkCancelled();
        sink.add(bytes);
        received += bytes.length;
        final now = DateTime.now();
        if (now.difference(lastUpdate) >= const Duration(milliseconds: 180)) {
          lastUpdate = now;
          final fraction = response.contentLength > 0
              ? (received / response.contentLength).clamp(0.0, 1.0)
              : 0.0;
          onProgress?.call(
            '$label (${(received / (1024 * 1024)).toStringAsFixed(1)} MB)',
            progressStart + (progressEnd - progressStart) * fraction,
          );
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (received < 32) throw FileSystemException('$label was empty.', path);
  }

  static HttpClient _newClient() {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25)
      ..idleTimeout = const Duration(seconds: 30);
    return client;
  }

  static Future<String?> _findInDirectory(String directory) async {
    final root = Directory(directory);
    if (!await root.exists()) return null;
    await for (final entity in root.list(recursive: true)) {
      if (entity is File &&
          p.basename(entity.path).toLowerCase() ==
              (Platform.isWindows ? 'piper.exe' : 'piper')) {
        return entity.path;
      }
    }
    return null;
  }

  static Future<void> _extractZipSafely(
    String archivePath,
    String destinationPath,
  ) async {
    final scriptPath = p.join(p.dirname(archivePath), 'extract_piper.ps1');
    await File(scriptPath).writeAsString(r'''
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Path]::GetFullPath($args[0])
$destination = [IO.Path]::GetFullPath($args[1])
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
  foreach ($entry in $zip.Entries) {
    $name = $entry.FullName.Replace('\', '/')
    if ($name.StartsWith('/') -or $name -match '(^|/)\.\.(/|$)' -or $name -match '^[A-Za-z]:') {
      throw "Unsafe path in Piper release archive: $name"
    }
  }
} finally {
  $zip.Dispose()
}
Expand-Archive -LiteralPath $archive -DestinationPath $destination -Force
''', encoding: utf8, flush: true);
    final process = await Process.start(
      'powershell.exe',
      [
        '-NoProfile',
        '-NonInteractive',
        '-ExecutionPolicy',
        'Bypass',
        '-File',
        scriptPath,
        archivePath,
        destinationPath,
      ],
    );
    _activeProcess = process;
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    try {
      final exitCode = await process.exitCode.timeout(
        const Duration(minutes: 3),
        onTimeout: () {
          process.kill();
          throw TimeoutException('Piper archive extraction timed out.');
        },
      );
      final output = await Future.wait([stderrFuture, stdoutFuture]);
      _checkCancelled();
      if (exitCode == 0) return;
      throw ProcessException(
        'powershell.exe',
        const ['Expand-Archive'],
        output.first.toString().trim(),
        exitCode,
      );
    } finally {
      if (identical(_activeProcess, process)) _activeProcess = null;
    }
  }

  static Future<void> _copyDirectoryContents(
    String sourcePath,
    String destinationPath,
  ) async {
    final source = Directory(sourcePath);
    await for (final entity in source.list(recursive: true)) {
      _checkCancelled();
      final relative = p.relative(entity.path, from: sourcePath);
      final target = p.join(destinationPath, relative);
      if (entity is Directory) {
        await Directory(target).create(recursive: true);
      } else if (entity is File) {
        await File(target).parent.create(recursive: true);
        await entity.copy(target);
      }
    }
  }

  static List<String> _splitSentences(String text, {int maxChars = 900}) {
    final sentences = text
        .split(RegExp(r'(?<=[.!?。！？])\s+|\r?\n+'))
        .map((sentence) => sentence.trim())
        .where((sentence) => sentence.isNotEmpty);
    final chunks = <String>[];
    var buffer = StringBuffer();
    for (final sentence in sentences) {
      if (sentence.length > maxChars) {
        if (buffer.isNotEmpty) {
          chunks.add(buffer.toString());
          buffer = StringBuffer();
        }
        var longPart = StringBuffer();
        for (final word in sentence.split(RegExp(r'\s+'))) {
          if (longPart.isNotEmpty && longPart.length + word.length + 1 > maxChars) {
            chunks.add(longPart.toString());
            longPart = StringBuffer();
          }
          if (longPart.isNotEmpty) longPart.write(' ');
          longPart.write(word);
        }
        if (longPart.isNotEmpty) chunks.add(longPart.toString());
        continue;
      }
      if (buffer.isNotEmpty && buffer.length + sentence.length + 1 > maxChars) {
        chunks.add(buffer.toString());
        buffer = StringBuffer();
      }
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(sentence);
    }
    if (buffer.isNotEmpty) chunks.add(buffer.toString());
    return chunks.isEmpty ? [text.trim()] : chunks;
  }

  static String _safeVoiceId(String id) =>
      id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');

  static void _checkCancelled() {
    if (_cancelRequested) throw StateError('Piper operation was cancelled.');
  }
}
