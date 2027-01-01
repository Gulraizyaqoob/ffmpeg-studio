import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/documentary_project.dart';
import '../widgets/image_studio_stock_panel.dart';
import 'auto_doc_workspace.dart';
import 'ffmpeg_service.dart';
import 'stock_video_service.dart';

class AutoDocMediaAsset {
  final String id;
  final String provider;
  final String path;
  final AutoDocMediaKind kind;
  final String? sourcePath;
  final DocumentaryMotionPreset? motionPreset;

  const AutoDocMediaAsset({
    required this.id,
    required this.provider,
    required this.path,
    required this.kind,
    this.sourcePath,
    this.motionPreset,
  });
}

class MultiSourceStockRouter {
  static const Duration providerCooldown = Duration(seconds: 60);
  static const int maxVideoBytes = 50 * 1024 * 1024; // 50 MB max per stock video
  static const int maxImageBytes = 15 * 1024 * 1024; // 15 MB max per stock image
  static const Duration searchTimeout = Duration(seconds: 25);
  static const Duration videoDownloadTimeout = Duration(seconds: 35);
  static const Duration imageDownloadTimeout = Duration(seconds: 25);
  static const Duration streamIdleTimeout = Duration(seconds: 15);

  static const List<({String id, String label, bool requiresKey})> videoProviders = [
    (id: 'mixkit', label: 'Mixkit', requiresKey: false),
    (id: 'pexels', label: 'Pexels', requiresKey: true),
    (id: 'pixabay', label: 'Pixabay', requiresKey: true),
    (id: 'coverr', label: 'Coverr', requiresKey: true),
    (id: 'wikimedia', label: 'Wikimedia', requiresKey: false),
    (id: 'archive', label: 'Archive', requiresKey: false),
    (id: 'nasa', label: 'NASA', requiresKey: false),
  ];
  static const List<({String id, String label, bool requiresKey})> imageProviders = [
    (id: 'unsplash', label: 'Unsplash', requiresKey: false),
    (id: 'webhd', label: 'Bing Images', requiresKey: false),
    (id: 'openverse', label: 'Openverse', requiresKey: false),
    (id: 'wikimedia', label: 'Wikimedia', requiresKey: false),
    (id: 'pexels', label: 'Pexels', requiresKey: true),
    (id: 'pixabay', label: 'Pixabay', requiresKey: true),
  ];

  final AutoDocWorkspace workspace;
  final Set<String> usedMediaIds = {};
  final Map<String, DateTime> _cooldownUntil = {};
  int _videoRotationIndex = 0;
  int _imageRotationIndex = 0;
  int _imageMotionIndex = 0;

  MultiSourceStockRouter({required this.workspace});

  Future<AutoDocMediaAsset?> findSceneMedia({
    required int sceneNumber,
    required String keywords,
    double durationSec = 5.0,
  }) async {
    StockVideoKeys.ensureLoaded(forceReload: true);
    _refreshImageProviderKeys();
    final video = await _searchAndDownloadVideo(
      sceneNumber: sceneNumber,
      query: keywords,
    );
    if (video != null) return video;
    return _searchAndDownloadImage(
      sceneNumber: sceneNumber,
      query: keywords,
      durationSec: durationSec,
    );
  }

  List<({String id, String label, bool requiresKey})> get activeVideoProviders {
    StockVideoKeys.ensureLoaded(forceReload: true);
    return videoProviders
        .where((provider) =>
            _hasKey(provider.id, provider.requiresKey, image: false) &&
            !_isCoolingDown(provider.id, 'video'))
        .toList();
  }

  List<({String id, String label, bool requiresKey})> get activeImageProviders {
    _refreshImageProviderKeys();
    return imageProviders
        .where((provider) =>
            _hasKey(provider.id, provider.requiresKey, image: true) &&
            !_isCoolingDown(provider.id, 'image'))
        .toList();
  }

  bool _hasKey(String id, bool requiresKey, {required bool image}) {
    if (!requiresKey) return true;
    final key = switch (id) {
      'pexels' => image
          ? (StockMediaKeys.pexelsKey.trim().isNotEmpty
              ? StockMediaKeys.pexelsKey
              : StockVideoKeys.pexelsKey)
          : StockVideoKeys.pexelsKey,
      'pixabay' => image
          ? (StockMediaKeys.pixabayKey.trim().isNotEmpty
              ? StockMediaKeys.pixabayKey
              : StockVideoKeys.pixabayKey)
          : StockVideoKeys.pixabayKey,
      'coverr' => StockVideoKeys.coverrKey,
      _ => '',
    };
    return key.trim().isNotEmpty;
  }

  void _refreshImageProviderKeys() {
    StockVideoKeys.ensureLoaded(forceReload: true);
    StockMediaKeys.ensureLoaded();
    if (StockMediaKeys.pexelsKey.trim().isEmpty) {
      StockMediaKeys.pexelsKey = StockVideoKeys.pexelsKey;
    }
    if (StockMediaKeys.pixabayKey.trim().isEmpty) {
      StockMediaKeys.pixabayKey = StockVideoKeys.pixabayKey;
    }
  }

  bool _isCoolingDown(String id, String type) {
    final until = _cooldownUntil['$type:$id'];
    if (until == null) return false;
    if (DateTime.now().isBefore(until)) return true;
    _cooldownUntil.remove('$type:$id');
    return false;
  }

  void _coolDown(String id, String type) {
    _cooldownUntil['$type:$id'] =
        DateTime.now().add(providerCooldown);
  }

  List<T> _rotation<T extends ({String id, String label, bool requiresKey})>(
    List<T> providers,
    int index, {
    required bool prioritizeTopic,
    required String query,
    required bool images,
  }) {
    if (providers.isEmpty) return const [];
    final start = index % providers.length;
    final rotated = <T>[
      for (int offset = 0; offset < providers.length; offset++)
        providers[(start + offset) % providers.length],
    ];
    if (!prioritizeTopic) return rotated;

    final lowered = query.toLowerCase();
    const spaceTerms = [
      'space', 'astronomy', 'astronomical', 'planet', 'star', 'galaxy',
      'universe', 'cosmos', 'moon', 'mars', 'rocket', 'nasa', 'science',
      'solar', 'satellite', 'nebula', 'earth',
    ];
    const historyTerms = [
      'history', 'historical', 'ancient', 'archaeology', 'archival',
      'archive', 'educational', 'historic', 'war', 'civilization',
      'documentary', 'museum', 'century',
    ];
    List<String> preferredIds = const [];
    if (spaceTerms.any(lowered.contains)) {
      preferredIds = const ['nasa'];
    } else if (historyTerms.any(lowered.contains)) {
      preferredIds = images ? const ['wikimedia'] : const ['wikimedia', 'archive'];
    }
    if (preferredIds.isEmpty) return rotated;
    final preferred =
        rotated.where((provider) => preferredIds.contains(provider.id));
    if (preferred.isEmpty) return rotated;
    return [
      ...preferred,
      ...rotated.where((provider) => !preferredIds.contains(provider.id)),
    ];
  }

  Future<AutoDocMediaAsset?> _searchAndDownloadVideo({
    required int sceneNumber,
    required String query,
  }) async {
    final providers = activeVideoProviders;
    if (providers.isEmpty) return null;
    final rotation = _rotation(
      providers,
      _videoRotationIndex,
      prioritizeTopic: true,
      query: query,
      images: false,
    );
    _videoRotationIndex = (_videoRotationIndex + 1) % providers.length;

    for (final provider in rotation) {
      try {
        final matches = await StockVideoService.searchVideos(
          query: query,
          source: provider.id,
          orientation: 'landscape',
          limitPerSource: 12,
        ).timeout(searchTimeout);
        var skippedOversized = 0;
        for (final item in matches) {
          if ((item.width > 0 && item.height > item.width) ||
              _alreadyUsed(item.id, item.downloadUrl)) {
            continue;
          }
          final outputPath = workspace.mediaPath(
            kind: AutoDocMediaKind.video,
            sceneNumber: sceneNumber,
            provider: provider.id,
            extension: 'mp4',
          );
          try {
            await _downloadVideo(item, outputPath, provider.id);
          } on _OversizedMediaException {
            await _deleteIfPresent(outputPath);
            if (++skippedOversized >= 3) break;
            continue;
          }
          if (!await _isUsableVideo(outputPath)) {
            await _deleteIfPresent(outputPath);
            continue;
          }
          _markUsed(item.id, item.downloadUrl);
          return AutoDocMediaAsset(
            id: item.id,
            provider: provider.label,
            path: outputPath,
            kind: AutoDocMediaKind.video,
          );
        }
      } on _ProviderRequestFailure catch (e) {
        if (e.cooldown) _coolDown(provider.id, 'video');
      } on SocketException {
        _coolDown(provider.id, 'video');
      } on HttpException {
        _coolDown(provider.id, 'video');
      } on TimeoutException {
        _coolDown(provider.id, 'video');
      } on IOException {
        _coolDown(provider.id, 'video');
      }
    }
    return null;
  }

  Future<AutoDocMediaAsset?> _searchAndDownloadImage({
    required int sceneNumber,
    required String query,
    required double durationSec,
  }) async {
    final providers = activeImageProviders;
    if (providers.isEmpty) return null;
    final rotation = _rotation(
      providers,
      _imageRotationIndex,
      prioritizeTopic: true,
      query: query,
      images: true,
    );
    _imageRotationIndex = (_imageRotationIndex + 1) % providers.length;

    for (final provider in rotation) {
      try {
        final photoQuery = provider.id == 'webhd'
            ? '$query landscape wide photograph'
            : '$query landscape photograph';
        final matches = await StockMediaService.search(
          query: photoQuery,
          category: 'photos',
          sourceFilter: provider.id,
          page: 1,
        ).timeout(searchTimeout);
        for (final item in matches) {
          if (item.isTransparentPng ||
              _isBingCutout(item.downloadUrl) ||
              _isObviouslyNotLandscape(item)) {
            continue;
          }
          if (_alreadyUsed(item.id, item.downloadUrl)) continue;
          final extension = await _downloadImage(item, sceneNumber, provider.id);
          if (extension == null) continue;
          final outputPath = workspace.mediaPath(
            kind: AutoDocMediaKind.image,
            sceneNumber: sceneNumber,
            provider: provider.id,
            extension: extension,
          );
          if (!await _imageIsLandscape(outputPath)) {
            await _deleteIfPresent(outputPath);
            continue;
          }
          const motions = [
            DocumentaryMotionPreset.slowZoomIn,
            DocumentaryMotionPreset.slowZoomOut,
            DocumentaryMotionPreset.panLeftToRight,
            DocumentaryMotionPreset.panRightToLeft,
          ];
          final motion = motions[_imageMotionIndex++ % motions.length];
          final renderedPath = workspace.mediaPath(
            kind: AutoDocMediaKind.video,
            sceneNumber: sceneNumber,
            provider: '${provider.id}_ken_burns',
            extension: 'mp4',
          );
          await _renderKenBurns(outputPath, renderedPath, motion, durationSec);
          _markUsed(item.id, item.downloadUrl);
          return AutoDocMediaAsset(
            id: item.id,
            provider: provider.label,
            path: renderedPath,
            kind: AutoDocMediaKind.image,
            sourcePath: outputPath,
            motionPreset: motion,
          );
        }
      } on _ProviderRequestFailure catch (e) {
        if (e.cooldown) _coolDown(provider.id, 'image');
      } on SocketException {
        _coolDown(provider.id, 'image');
      } on HttpException {
        _coolDown(provider.id, 'image');
      } on TimeoutException {
        _coolDown(provider.id, 'image');
      } on IOException {
        _coolDown(provider.id, 'image');
      }
    }
    return null;
  }

  bool _isObviouslyNotLandscape(StockMediaItem item) {
    if (item.width > 0 && item.height > 0) {
      return item.width < item.height || item.width / item.height < 1.15;
    }
    return false;
  }

  bool _isBingCutout(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    const blocked = [
      'pngegg',
      'pngwing',
      'pngmart',
      'pngall',
      'stickpng',
      'freepng',
      'nicepng',
      'cleanpng',
      'kindpng',
      'pngplay',
      'pngarts',
    ];
    return blocked.any(host.contains);
  }

  bool _alreadyUsed(String id, String url) =>
      usedMediaIds.contains(id) || usedMediaIds.contains('url:$url');

  void _markUsed(String id, String url) {
    usedMediaIds
      ..add(id)
      ..add('url:$url');
  }

  Future<void> _downloadVideo(
    StockVideoItem item,
    String outputPath,
    String providerId,
  ) async {
    final candidates = item.resolveCandidateUrls('1080p');
    Object? lastError;
    for (final url in candidates) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 18)
        ..userAgent = StockVideoService.browserUserAgent;
      try {
        final request = await client.getUrl(Uri.parse(url));
        request.headers.set(HttpHeaders.acceptHeader, 'video/*,*/*;q=0.8');
        final response =
            await request.close().timeout(const Duration(seconds: 20));
        if (response.statusCode == 429 || response.statusCode >= 500) {
          await response.drain<void>().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          throw _ProviderRequestFailure(
            providerId,
            response.statusCode,
            cooldown: true,
          );
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          await response.drain<void>().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          throw HttpException(
            'HTTP ${response.statusCode} while downloading from $providerId.',
          );
        }
        if (response.contentLength > maxVideoBytes) {
          throw _OversizedMediaException(
            'Skipping $providerId clip exceeding 50 MB (${response.contentLength} bytes).',
          );
        }
        final uriExt = p.extension(Uri.parse(url).path).toLowerCase();
        final sourceExt = const {'.mp4', '.webm', '.ogv'}.contains(uriExt)
            ? uriExt
            : '.mp4';
        final rawPath = sourceExt == '.mp4'
            ? outputPath
            : p.join(
                p.dirname(outputPath),
                '${p.basenameWithoutExtension(outputPath)}_source$sourceExt',
              );
        final file = File(rawPath);
        final sink = file.openWrite();
        var downloadedBytes = 0;
        final deadline = DateTime.now().add(videoDownloadTimeout);
        try {
          await for (final chunk in response.timeout(streamIdleTimeout)) {
            downloadedBytes += chunk.length;
            if (downloadedBytes > maxVideoBytes) {
              throw _OversizedMediaException(
                'Aborted $providerId download exceeding 50 MB.',
              );
            }
            if (DateTime.now().isAfter(deadline)) {
              throw TimeoutException(
                'Video download from $providerId exceeded ${videoDownloadTimeout.inSeconds}s.',
              );
            }
            sink.add(chunk);
          }
          await sink.flush();
        } catch (_) {
          try {
            await sink.close();
          } catch (_) {}
          await _deleteIfPresent(rawPath);
          rethrow;
        }
        await sink.close();
        if (!file.existsSync() || file.lengthSync() < 16000) {
          await _deleteIfPresent(rawPath);
          throw HttpException('Downloaded stock video was empty or invalid.');
        }
        if (rawPath != outputPath) {
          await _runFfmpeg([
            '-y',
            '-i',
            rawPath,
            '-map',
            '0:v:0',
            '-c:v',
            'libx264',
            '-preset',
            'veryfast',
            '-crf',
            '22',
            '-an',
            '-movflags',
            '+faststart',
            outputPath,
          ]);
          await _deleteIfPresent(rawPath);
        }
        return;
      } on _ProviderRequestFailure {
        rethrow;
      } on _OversizedMediaException catch (e) {
        lastError = e;
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    if (lastError is _OversizedMediaException) {
      throw lastError;
    }
    if (lastError is TimeoutException) {
      throw lastError;
    }
    throw HttpException('Unable to download ${item.source} stock video: $lastError');
  }

  Future<String?> _downloadImage(
    StockMediaItem item,
    int sceneNumber,
    String providerId,
  ) async {
    // Only full-resolution candidates: NEVER fall back to item.thumbUrl.
    final candidates = item.downloadCandidates;
    TimeoutException? lastTimeout;
    for (final url in candidates) {
      if (url.trim().isEmpty) continue;
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 18)
        ..userAgent = StockVideoService.browserUserAgent;
      String? partialPath;
      try {
        final request = await client.getUrl(Uri.parse(url));
        request.headers.set(HttpHeaders.acceptHeader, 'image/*,*/*;q=0.8');
        final response =
            await request.close().timeout(const Duration(seconds: 20));
        if (response.statusCode == 429 || response.statusCode >= 500) {
          await response.drain<void>().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          throw _ProviderRequestFailure(
            providerId,
            response.statusCode,
            cooldown: true,
          );
        }
        if (response.statusCode < 200 || response.statusCode >= 300) {
          await response.drain<void>().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          continue;
        }
        final contentType =
            (response.headers.value(HttpHeaders.contentTypeHeader) ?? '')
                .toLowerCase();
        if (contentType.contains('text/html') ||
            contentType.contains('application/json')) {
          await response.drain<void>().timeout(
            const Duration(seconds: 3),
            onTimeout: () {},
          );
          continue;
        }
        if (response.contentLength > maxImageBytes) {
          continue;
        }
        final bytes = <int>[];
        final deadline = DateTime.now().add(imageDownloadTimeout);
        var oversized = false;
        await for (final chunk in response.timeout(streamIdleTimeout)) {
          if (bytes.length + chunk.length > maxImageBytes) {
            oversized = true;
            break;
          }
          if (DateTime.now().isAfter(deadline)) {
            throw TimeoutException(
              'Image download from $providerId exceeded ${imageDownloadTimeout.inSeconds}s.',
            );
          }
          bytes.addAll(chunk);
        }
        if (oversized) continue;
        final extension = _imageExtension(bytes);
        if (extension == null) continue;
        partialPath = workspace.mediaPath(
          kind: AutoDocMediaKind.image,
          sceneNumber: sceneNumber,
          provider: providerId,
          extension: extension,
        );
        await File(partialPath).writeAsBytes(bytes, flush: true);
        return extension;
      } on _ProviderRequestFailure {
        rethrow;
      } on SocketException {
        rethrow;
      } on HttpException {
        rethrow;
      } on TimeoutException catch (e) {
        lastTimeout = e;
        continue;
      } on FormatException {
        continue;
      } finally {
        if (partialPath != null && !File(partialPath).existsSync()) {
          await _deleteIfPresent(partialPath);
        }
        client.close(force: true);
      }
    }
    if (lastTimeout != null) throw lastTimeout;
    return null;
  }

  String? _imageExtension(List<int> bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 12 &&
        ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
        ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP') {
      return 'webp';
    }
    return null;
  }

  Future<bool> _imageIsLandscape(String imagePath) async {
    final dims = await _probeDimensions(imagePath);
    return dims != null &&
        dims.width >= 320 &&
        dims.height >= 180 &&
        dims.width / dims.height >= 1.15;
  }

  Future<bool> _isUsableVideo(String videoPath) async {
    if (!File(videoPath).existsSync() || File(videoPath).lengthSync() < 16000) {
      return false;
    }
    final dims = await _probeDimensions(videoPath);
    return dims != null && dims.width >= dims.height && dims.width >= 640;
  }

  Future<({int width, int height})?> _probeDimensions(String mediaPath) async {
    final result = await Process.run(FFmpegService.ffmpegPath, ['-i', mediaPath]);
    final match = RegExp(r'Video:.*?(\d{2,5})x(\d{2,5})')
        .firstMatch(result.stderr.toString());
    if (match == null) return null;
    final width = int.tryParse(match.group(1)!) ?? 0;
    final height = int.tryParse(match.group(2)!) ?? 0;
    if (width <= 0 || height <= 0) return null;
    return (width: width, height: height);
  }

  Future<void> _renderKenBurns(
    String imagePath,
    String outputPath,
    DocumentaryMotionPreset preset,
    double durationSec,
  ) async {
    const width = 1920;
    const height = 1080;
    const fps = 30;
    final frames = (durationSec * fps).round();
    final zoomPan = switch (preset) {
      DocumentaryMotionPreset.slowZoomIn =>
        "zoompan=z='1+0.12*(on/$frames)':x='(iw-iw/zoom)*0.44':y='(ih-ih/zoom)*0.42':d=$frames:s=${width}x$height:fps=$fps",
      DocumentaryMotionPreset.slowZoomOut =>
        "zoompan=z='1.12-0.12*(on/$frames)':x='(iw-iw/zoom)/2':y='(ih-ih/zoom)/2':d=$frames:s=${width}x$height:fps=$fps",
      DocumentaryMotionPreset.panLeftToRight =>
        "zoompan=z='1.10':x='(iw-iw/zoom)*(on/$frames)':y='(ih-ih/zoom)/2':d=$frames:s=${width}x$height:fps=$fps",
      DocumentaryMotionPreset.panRightToLeft =>
        "zoompan=z='1.10':x='(iw-iw/zoom)*(1-on/$frames)':y='(ih-ih/zoom)/2':d=$frames:s=${width}x$height:fps=$fps",
      DocumentaryMotionPreset.diagonalDrift =>
        "zoompan=z='1+0.08*(on/$frames)':x='(iw-iw/zoom)*(0.18+0.64*(on/$frames))':y='(ih-ih/zoom)*(0.18+0.64*(on/$frames))':d=$frames:s=${width}x$height:fps=$fps",
      DocumentaryMotionPreset.dramaticPush =>
        "zoompan=z='1+0.14*(on/$frames)':x='(iw-iw/zoom)/2':y='(ih-ih/zoom)*0.46':d=$frames:s=${width}x$height:fps=$fps,vignette=PI/5",
    };
    await _runFfmpeg([
      '-y',
      '-loop',
      '1',
      '-i',
      imagePath,
      '-vf',
      'scale=3840:2160:force_original_aspect_ratio=increase:flags=lanczos,'
          'crop=3840:2160,$zoomPan,format=yuv420p',
      '-t',
      durationSec.toStringAsFixed(3),
      '-r',
      '$fps',
      '-c:v',
      'libx264',
      '-preset',
      'veryfast',
      '-crf',
      '21',
      '-an',
      outputPath,
    ]);
  }

  Future<void> _runFfmpeg(List<String> args) async {
    final result = await Process.run(FFmpegService.ffmpegPath, args);
    if (result.exitCode != 0) {
      throw ProcessException(
        FFmpegService.ffmpegPath,
        args,
        result.stderr.toString(),
        result.exitCode,
      );
    }
  }

  Future<void> _deleteIfPresent(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }
}

class _ProviderRequestFailure implements Exception {
  final String providerId;
  final int statusCode;
  final bool cooldown;

  const _ProviderRequestFailure(
    this.providerId,
    this.statusCode, {
    required this.cooldown,
  });
}

class _OversizedMediaException implements Exception {
  final String message;

  const _OversizedMediaException(this.message);

  @override
  String toString() => message;
}
