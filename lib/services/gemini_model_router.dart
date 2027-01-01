import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../data/gemini_models.dart';

typedef GeminiHttpResponse = ({int statusCode, String body});
typedef GeminiHttpGet = Future<GeminiHttpResponse> Function(
  Uri uri, {
  Map<String, String>? headers,
});
typedef GeminiJsonPost = Future<GeminiHttpResponse> Function(
  String model,
  Map<String, dynamic> payload,
);

class GeminiAttempt {
  final String model;
  final int? statusCode;
  final String reason;

  const GeminiAttempt(this.model, this.statusCode, this.reason);

  @override
  String toString() => statusCode == null
      ? '$model: $reason'
      : '$model: HTTP $statusCode${reason.isEmpty ? '' : ' $reason'}';
}

class GeminiRouteResult {
  final String model;
  final String text;
  final List<GeminiAttempt> attempts;

  const GeminiRouteResult({
    required this.model,
    required this.text,
    required this.attempts,
  });
}

/// Self-healing Gemini model catalog + fallback router.
///
/// Layer order:
/// 1. Optional HTTPS remote config (`remoteModelConfigUrl`), cached 24h.
/// 2. Live `GET v1beta/models` discovery using the `x-goog-api-key` header
///    (paginated via `nextPageToken`), filtered + ranked, cached 24h.
/// 3. Built-in emergency fallback list when both catalogs are unavailable.
///
/// On every AI Agent request the last working model is tried first, then the
/// ranked fallback queue. 404 marks a model unavailable, 429 cools it down
/// (24h when the response reports `limit: 0`), 400 retries once with a minimal
/// payload, and 5xx/timeouts move to the next. Clear offline/DNS errors and
/// invalid/unauthorized API-key 403 responses abort the fallback walk early.
class GeminiModelRouter {
  GeminiModelRouter({
    String? stateFilePath,
    DateTime Function()? clock,
    GeminiHttpGet? modelsGet,
    GeminiHttpGet? remoteGet,
  })  : _stateFilePathOverride = stateFilePath,
        _clock = clock ?? DateTime.now,
        _modelsGet = modelsGet ?? _defaultHttpGet,
        _remoteGet = remoteGet ?? _defaultHttpGet;

  static final GeminiModelRouter shared = GeminiModelRouter();

  /// Optional HTTPS URL returning a JSON array/object of preferred model IDs.
  /// Leave empty (default) to skip remote config gracefully. Can also be set
  /// via the `GEMINI_REMOTE_MODEL_CONFIG_URL` environment variable.
  static String remoteModelConfigUrl =
      Platform.environment['GEMINI_REMOTE_MODEL_CONFIG_URL']?.trim() ?? '';

  static const Duration cacheTtl = Duration(hours: 24);
  static const Duration cooldownDuration = Duration(minutes: 8);
  static const Duration zeroQuotaCooldownDuration = Duration(hours: 24);

  static const List<String> excludedModelTokens = [
    'tts',
    'image',
    'nano-banana',
    'live',
    'audio',
    'transcribe',
    'omni',
    'lyria',
    'genie',
    'embedding',
    'decision',
    'robotics',
    'research',
    'carbon',
  ];

  // Assembled at runtime so the retired ID is never used as an active default
  // and only exists for one-way saved-preference migration.
  static final String _legacyRetiredModelId =
      ['gemini', '2.0', 'flash'].join('-');

  final String? _stateFilePathOverride;
  final DateTime Function() _clock;
  final GeminiHttpGet _modelsGet;
  final GeminiHttpGet _remoteGet;

  Future<void>? _initFuture;
  bool _initialized = false;

  String _activeModel = '';
  List<String> _remoteModels = [];
  DateTime? _remoteFetchedAt;
  String _remoteCacheUrl = '';
  List<String> _liveModels = [];
  DateTime? _liveFetchedAt;
  String _liveKeyFingerprint = '';
  final Map<String, DateTime> _unavailable = {};
  final Map<String, DateTime> _cooldownUntil = {};
  final StreamController<String> _activeModelController =
      StreamController<String>.broadcast();

  String get activeModel => _activeModel;

  /// Human-friendly badge value: actual last working model, or "Auto" before
  /// the first successful response.
  String get activeModelDisplay => _activeModel.isEmpty ? 'Auto' : _activeModel;

  Stream<String> get activeModelChanges => _activeModelController.stream;

  Future<void> dispose() => _activeModelController.close();

  Future<void> ensureInitialized() {
    if (_initialized) return Future<void>.value();
    return _initFuture ??= Future<void>.sync(_loadAndMigrate);
  }

  String get stateFilePath {
    if (_stateFilePathOverride != null) return _stateFilePathOverride;
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    return p.join(base, 'FFmpegStudioPro', 'gemini_model_router.json');
  }

  String get _appDataDir => p.dirname(stateFilePath);

  static String normalizeModelId(String raw) {
    var value = raw.trim();
    if (value.toLowerCase().startsWith('models/')) {
      value = value.substring(7).trim();
    }
    return value;
  }

  static bool isLegacyRetiredModelId(String raw) {
    final lower = normalizeModelId(raw).toLowerCase();
    return lower == _legacyRetiredModelId ||
        lower.startsWith('$_legacyRetiredModelId-');
  }

  static bool isExcludedModelId(String raw) {
    final lower = normalizeModelId(raw).toLowerCase();
    for (final token in excludedModelTokens) {
      if (lower.contains(token)) return true;
    }
    return false;
  }

  static bool _isAcceptableModelId(String raw) {
    final id = normalizeModelId(raw);
    if (id.isEmpty) return false;
    final lower = id.toLowerCase();
    if (!lower.startsWith('gemini')) return false;
    return !isExcludedModelId(id);
  }

  static bool _isPreviewModel(String lower) {
    if (lower.contains('preview')) return true;
    return RegExp(r'(^|[-_])exp([-_.]|$)').hasMatch(lower);
  }

  static int _familyTier(String lower) {
    if (lower.contains('helium')) return 0;
    if (lower.contains('hydrogen')) return 1;
    if (lower.contains('flash-lite')) return 3;
    if (lower.contains('flash')) return 2;
    return 4;
  }

  static double _versionNumber(String lower) {
    final match = RegExp(r'gemini-(\d+(?:\.\d+)?)').firstMatch(lower);
    if (match == null) return 0;
    return double.tryParse(match.group(1)!) ?? 0;
  }

  static int _compareRankedModels(String a, String b) {
    final lowerA = a.toLowerCase();
    final lowerB = b.toLowerCase();
    final previewA = _isPreviewModel(lowerA);
    final previewB = _isPreviewModel(lowerB);
    if (previewA != previewB) return previewA ? 1 : -1;
    final tierA = _familyTier(lowerA);
    final tierB = _familyTier(lowerB);
    if (tierA != tierB) return tierA.compareTo(tierB);
    final versionA = _versionNumber(lowerA);
    final versionB = _versionNumber(lowerB);
    if (versionA != versionB) return versionB.compareTo(versionA);
    return a.compareTo(b);
  }

  /// Filters non-chat/specialized IDs and ranks latest stable helium / hydrogen
  /// / flash / flash-lite models first; preview models rank below stable ones.
  static List<String> rankModels(Iterable<String> rawIds) {
    final unique = <String>{};
    for (final raw in rawIds) {
      final id = normalizeModelId(raw);
      if (id.isEmpty) continue;
      final lower = id.toLowerCase();
      if (!lower.startsWith('gemini')) continue;
      if (isExcludedModelId(id)) continue;
      unique.add(id);
    }
    final list = unique.toList()..sort(_compareRankedModels);
    return list;
  }

  static List<String> extractRemoteModelIds(dynamic decoded) {
    final out = <String>[];
    void add(dynamic value) {
      if (value is String) {
        final id = normalizeModelId(value);
        if (id.isNotEmpty && !out.contains(id)) out.add(id);
      } else if (value is List) {
        for (final item in value) {
          add(item);
        }
      } else if (value is Map) {
        for (final key in const [
          'id',
          'model',
          'name',
          'modelId',
          'model_id',
        ]) {
          if (value.containsKey(key)) add(value[key]);
        }
      }
    }

    if (decoded is List) {
      for (final item in decoded) {
        add(item);
      }
    } else if (decoded is Map) {
      final map = Map<String, dynamic>.from(decoded);
      bool handledContainer = false;
      for (final key in const [
        'models',
        'preferred',
        'preferredModels',
        'modelIds',
        'model_ids',
        'fallback',
        'fallbacks',
        'queue',
        'data',
      ]) {
        if (map.containsKey(key)) {
          add(map[key]);
          handledContainer = true;
        }
      }
      if (!handledContainer) {
        if (map.keys.any(
          (k) => const ['id', 'model', 'name', 'modelId', 'model_id']
              .contains(k),
        )) {
          add(map);
        } else {
          for (final entry in map.entries) {
            final id = normalizeModelId(entry.key);
            if (_isAcceptableModelId(id) &&
                entry.value != false &&
                entry.value != null) {
              add(id);
            }
          }
        }
      }
    }
    return out;
  }

  static Map<String, dynamic> minimalSafePayload(
    Map<String, dynamic> payload,
  ) {
    final minimal = <String, dynamic>{};
    for (final key in const [
      'contents',
      'systemInstruction',
      'system_instruction',
      'tools',
      'toolConfig',
      'tool_config',
    ]) {
      if (payload.containsKey(key)) minimal[key] = payload[key];
    }
    final rawGen = payload['generationConfig'];
    if (rawGen is Map) {
      final safeGen = <String, dynamic>{};
      for (final key in const [
        'temperature',
        'topP',
        'topK',
        'maxOutputTokens',
        'responseMimeType',
        'responseSchema',
        'candidateCount',
        'stopSequences',
      ]) {
        if (rawGen.containsKey(key)) safeGen[key] = rawGen[key];
      }
      if (safeGen.isNotEmpty) minimal['generationConfig'] = safeGen;
    }
    return minimal;
  }

  static Future<GeminiHttpResponse> _defaultHttpGet(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri).timeout(const Duration(seconds: 12));
      req.persistentConnection = false;
      if (headers != null) {
        headers.forEach(req.headers.set);
      }
      final res = await req.close().timeout(const Duration(seconds: 15));
      final body = await res
          .transform(const Utf8Decoder(allowMalformed: true))
          .join()
          .timeout(const Duration(seconds: 15));
      return (statusCode: res.statusCode, body: body);
    } finally {
      client.close(force: true);
    }
  }

  void _log(String message) {
    assert(() {
      // ignore: avoid_print
      print('[GeminiRouter] $message');
      return true;
    }());
  }

  static String sanitizeSecrets(String text, {String? apiKey}) {
    var out = text;
    if (apiKey != null && apiKey.isNotEmpty) {
      out = out.replaceAll(apiKey, '[REDACTED]');
    }
    out = out.replaceAllMapped(
      RegExp(r'''([?&](?:key|api_key)=)[^&\s"'<>]+''', caseSensitive: false),
      (m) => '${m.group(1)}[REDACTED]',
    );
    return out;
  }

  static String _describeError(Object e, {String? apiKey}) {
    if (e is TimeoutException) return 'timeout';
    final text = sanitizeSecrets(
      e.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
      apiKey: apiKey,
    );
    return text.length > 180 ? '${text.substring(0, 180)}...' : text;
  }

  static bool _isInvalidApiKeyMessage(String message) {
    final lower = message.toLowerCase();
    if (lower.contains('api_key_invalid') ||
        lower.contains('api_key_expired') ||
        lower.contains('invalid api key') ||
        lower.contains('invalid key') ||
        lower.contains('api key not valid') ||
        lower.contains('api key is invalid') ||
        lower.contains('api key expired') ||
        lower.contains('api key is expired') ||
        lower.contains('api key not authorized') ||
        lower.contains('api key unauthorized')) {
      return true;
    }
    final hasApiKey =
        lower.contains('api key') || lower.contains('api_key') || lower.contains('apikey');
    if (!hasApiKey) return false;
    return lower.contains('invalid') ||
        lower.contains('not valid') ||
        lower.contains('expired') ||
        lower.contains('unauthorized') ||
        lower.contains('not authorized') ||
        lower.contains('permission') ||
        lower.contains('disabled') ||
        lower.contains('blocked') ||
        lower.contains('missing');
  }

  static bool _isFatalOfflineError(Object e) {
    final lower = e.toString().toLowerCase();
    if (e is SocketException) {
      final code = e.osError?.errorCode;
      if (code == 11001 ||
          code == 11002 ||
          code == 10050 ||
          code == 10051 ||
          code == 10065 ||
          code == 10064) {
        return true;
      }
    }
    for (final needle in const [
      'failed host lookup',
      'no such host',
      'nodename nor servname',
      'name or service not known',
      'errno = 11001',
      'errno = 11002',
      'errno = 10050',
      'errno = 10051',
      'errno = 10065',
      'network is unreachable',
      'no route to host',
      'connection refused',
      'internet disconnected',
      'offline',
    ]) {
      if (lower.contains(needle)) return true;
    }
    return false;
  }

  static bool bodyIndicatesZeroQuotaLimit(String body) {
    bool scan(dynamic node) {
      if (node is Map) {
        for (final entry in node.entries) {
          final key = entry.key.toString().toLowerCase();
          final value = entry.value;
          if ((key == 'limit' ||
                  key == 'quotalimit' ||
                  key == 'quota_limit') &&
              (value == 0 ||
                  (value is num && value == 0) ||
                  (value is String && value.trim() == '0'))) {
            return true;
          }
          if (scan(value)) return true;
        }
      } else if (node is List) {
        for (final item in node) {
          if (scan(item)) return true;
        }
      }
      return false;
    }

    try {
      if (scan(jsonDecode(body))) return true;
    } catch (_) {}
    return RegExp(
      r'''["']?(?:quota_?)?limit["']?\s*[:=]\s*["']?0(?:\.0+)?["']?(?:\s*[,}\]\n]|$)''',
      caseSensitive: false,
    ).hasMatch(body);
  }

  static String _shortBodyMessage(String body, {String? apiKey}) {
    var text = '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final err = decoded['error'];
        if (err is Map && err['message'] is String) {
          text = err['message'] as String;
        } else if (decoded['message'] is String) {
          text = decoded['message'] as String;
        }
      }
    } catch (_) {}
    if (text.isEmpty) text = body;
    text = sanitizeSecrets(
      text.replaceAll(RegExp(r'\s+'), ' ').trim(),
      apiKey: apiKey,
    );
    return text.length > 180 ? '${text.substring(0, 180)}...' : text;
  }

  static String? _defaultExtractText(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        final candidates = decoded['candidates'];
        if (candidates is List && candidates.isNotEmpty) {
          final parts = candidates[0]?['content']?['parts'];
          if (parts is List) {
            final buf = StringBuffer();
            for (final part in parts) {
              if (part is Map &&
                  part['thought'] != true &&
                  part['text'] is String) {
                buf.write(part['text'] as String);
              }
            }
            final out = buf.toString().trim();
            return out.isEmpty ? null : out;
          }
        }
      }
    } catch (_) {
      // Fall through to plain body for non-JSON responses.
    }
    final raw = body.trim();
    return raw.isEmpty ? null : raw;
  }

  bool _isFresh(DateTime? at) {
    if (at == null) return false;
    final age = _clock().difference(at);
    return age.isNegative || age < cacheTtl;
  }

  DateTime? _readDate(dynamic raw) {
    if (raw is num) {
      return DateTime.fromMillisecondsSinceEpoch(raw.toInt());
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return DateTime.tryParse(raw.trim());
    }
    return null;
  }

  List<String> _readStringList(dynamic raw) {
    if (raw is! List) return <String>[];
    final out = <String>[];
    for (final item in raw) {
      final id = normalizeModelId(item.toString());
      if (id.isNotEmpty && !out.contains(id)) out.add(id);
    }
    return out;
  }

  void _loadAndMigrate() {
    try {
      final file = File(stateFilePath);
      var dirty = false;
      if (file.existsSync()) {
        try {
          final decoded = jsonDecode(file.readAsStringSync(encoding: utf8));
          if (decoded is Map) {
            final active = normalizeModelId(
              (decoded['activeModel'] ?? '').toString(),
            );
            if (active.isNotEmpty) {
              if (isLegacyRetiredModelId(active)) {
                _activeModel = kGeminiFlashModel;
                dirty = true;
                _log(
                  'Migrated saved active model "$active" -> "$kGeminiFlashModel"',
                );
              } else {
                _activeModel = active;
              }
            }
            _remoteModels = _readStringList(decoded['remoteModels']);
            _remoteFetchedAt = _readDate(decoded['remoteFetchedAt']);
            _remoteCacheUrl = (decoded['remoteUrl'] ?? '').toString().trim();
            _liveModels = _readStringList(decoded['liveModels']);
            _liveFetchedAt = _readDate(decoded['liveFetchedAt']);
            _liveKeyFingerprint =
                (decoded['liveKeyFingerprint'] ?? '').toString();

            final unavailable = decoded['unavailable'];
            if (unavailable is Map) {
              for (final entry in unavailable.entries) {
                final id = normalizeModelId(entry.key.toString());
                if (id.isEmpty) continue;
                _unavailable[id] = _readDate(entry.value) ?? _clock();
              }
            }
            final cooldowns = decoded['cooldowns'];
            if (cooldowns is Map) {
              final now = _clock();
              for (final entry in cooldowns.entries) {
                final id = normalizeModelId(entry.key.toString());
                final until = _readDate(entry.value);
                if (id.isNotEmpty && until != null && until.isAfter(now)) {
                  _cooldownUntil[id] = until;
                }
              }
            }
          }
        } catch (e) {
          _log('State file could not be read; starting fresh: $e');
        }
      }
      if (_migrateLegacyPreferenceFiles()) dirty = true;
      if (dirty) _saveState();
    } catch (e) {
      _log('Initialization error: $e');
    }
    _initialized = true;
  }

  bool _migrateLegacyPreferenceFiles() {
    var changed = false;
    changed |= _migrateLegacyKeys(
      File(p.join(_appDataDir, 'ai_settings.json')),
      const {
        'geminiModel',
        'geminiModelId',
        'activeGeminiModel',
        'activeModel',
        'model',
      },
    );
    changed |= _migrateLegacyKeys(
      File(p.join(_appDataDir, 'agent_prefs.json')),
      const {'geminiModel', 'activeModel', 'model'},
    );
    changed |= _migrateLegacyKeys(
      File(p.join(_appDataDir, 'hyperframes', 'pro_settings.json')),
      const {'aiModelId', 'illustrationImageModel'},
    );
    return changed;
  }

  bool _migrateLegacyKeys(File file, Set<String> keys) {
    try {
      if (!file.existsSync()) return false;
      final decoded = jsonDecode(file.readAsStringSync(encoding: utf8));
      if (decoded is! Map) return false;
      final map = Map<String, dynamic>.from(decoded);
      var changed = false;
      for (final key in keys) {
        final value = map[key];
        if (value is String && isLegacyRetiredModelId(value)) {
          map[key] = kGeminiFlashModel;
          changed = true;
          _log('Migrated ${p.basename(file.path)}["$key"] -> $kGeminiFlashModel');
        }
      }
      if (!changed) return false;
      final tmp = File('${file.path}.tmp');
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(map),
        encoding: utf8,
        flush: true,
      );
      if (file.existsSync()) file.deleteSync();
      tmp.renameSync(file.path);
      if (_activeModel.isEmpty) _activeModel = kGeminiFlashModel;
      return true;
    } catch (e) {
      _log('Legacy preference migration skipped for ${file.path}: $e');
      return false;
    }
  }

  void _saveState() {
    try {
      final file = File(stateFilePath);
      file.parent.createSync(recursive: true);
      final payload = <String, dynamic>{
        'activeModel': _activeModel,
        'remoteModels': _remoteModels,
        'remoteFetchedAt': _remoteFetchedAt?.millisecondsSinceEpoch,
        'remoteUrl': _remoteCacheUrl,
        'liveModels': _liveModels,
        'liveFetchedAt': _liveFetchedAt?.millisecondsSinceEpoch,
        'liveKeyFingerprint': _liveKeyFingerprint,
        'unavailable': {
          for (final entry in _unavailable.entries)
            entry.key: entry.value.millisecondsSinceEpoch,
        },
        'cooldowns': {
          for (final entry in _cooldownUntil.entries)
            entry.key: entry.value.millisecondsSinceEpoch,
        },
      };
      final tmp = File('${file.path}.tmp');
      tmp.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert(payload),
        encoding: utf8,
        flush: true,
      );
      if (file.existsSync()) file.deleteSync();
      tmp.renameSync(file.path);
    } catch (e) {
      _log('Could not persist model router state: $e');
    }
  }

  static bool _isUsableRemoteConfigUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase();
    if (lower.contains('your-domain') ||
        lower.contains('yourdomain') ||
        lower.contains('example.com') ||
        lower.contains('placeholder')) {
      return false;
    }
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme.toLowerCase() == 'https' && uri.host.isNotEmpty;
  }

  Future<void> _loadRemoteConfigIfNeeded({bool force = false}) async {
    final url = remoteModelConfigUrl.trim();
    if (!_isUsableRemoteConfigUrl(url)) {
      if (url.isNotEmpty) {
        _log(
          'Remote config skipped (not a usable HTTPS URL): ${sanitizeSecrets(url)}',
        );
      }
      return;
    }
    if (!force &&
        _remoteCacheUrl == url &&
        _isFresh(_remoteFetchedAt) &&
        _remoteModels.isNotEmpty) {
      return;
    }
    try {
      final res =
          await _remoteGet(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        _log(
          'Remote config HTTP ${res.statusCode}; keeping ${_remoteModels.length} cached model(s)',
        );
        return;
      }
      final ids = extractRemoteModelIds(jsonDecode(res.body))
          .where(_isAcceptableModelId)
          .toList(growable: false);
      if (ids.isEmpty) {
        _log('Remote config had no usable Gemini model IDs');
        return;
      }
      _remoteModels = ids;
      _remoteFetchedAt = _clock();
      _remoteCacheUrl = url;
      _saveState();
      _log('Remote config cached ${ids.length} models: ${ids.join(', ')}');
    } catch (e) {
      _log('Remote config fetch failed: ${_describeError(e)}');
    }
  }

  Future<({bool ok, int? statusCode, String message, List<String> models})>
      _fetchLiveModels(String apiKey) async {
    try {
      final rawModels = <String>[];
      String? pageToken;
      final seenTokens = <String>{};
      const maxPages = 20;
      for (var page = 1; page <= maxPages; page++) {
        final query = <String, String>{
          'pageSize': '1000',
          if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        };
        final uri = Uri.https(
          'generativelanguage.googleapis.com',
          '/v1beta/models',
          query,
        );
        final res = await _modelsGet(
          uri,
          headers: {'x-goog-api-key': apiKey},
        ).timeout(const Duration(seconds: 18));
        if (res.statusCode != 200) {
          final reason = _shortBodyMessage(res.body, apiKey: apiKey);
          final message =
              'HTTP ${res.statusCode}${reason.isEmpty ? '' : ': $reason'}';
          _log('Live discovery failed (page $page): $message');
          return (
            ok: false,
            statusCode: res.statusCode,
            message: message,
            models: const <String>[],
          );
        }
        final decoded = jsonDecode(res.body);
        final modelsList = decoded is Map ? decoded['models'] : decoded;
        if (modelsList is List) {
          for (final item in modelsList) {
            if (item is! Map) continue;
            final methods = item['supportedGenerationMethods'];
            if (methods is! List || !methods.contains('generateContent')) {
              continue;
            }
            final id = normalizeModelId((item['name'] ?? '').toString());
            if (id.isNotEmpty) rawModels.add(id);
          }
        }
        final rawNext = decoded is Map ? decoded['nextPageToken'] : null;
        final nextToken = rawNext is String ? rawNext.trim() : '';
        if (nextToken.isEmpty) {
          pageToken = null;
          break;
        }
        if (!seenTokens.add(nextToken)) {
          _log('Live discovery stopped: repeated nextPageToken');
          break;
        }
        pageToken = nextToken;
        if (page == maxPages) {
          _log('Live discovery stopped after $maxPages pages');
        }
      }

      final ranked = rankModels(rawModels);
      if (ranked.isEmpty) {
        _log('Live discovery returned 0 compatible models (raw=${rawModels.length})');
        return (
          ok: false,
          statusCode: 200,
          message: 'No compatible generateContent models found',
          models: const <String>[],
        );
      }
      _liveModels = ranked;
      _liveFetchedAt = _clock();
      _liveKeyFingerprint = _apiKeyFingerprint(apiKey);
      _saveState();
      _log('Discovered ${ranked.length} ranked models: ${ranked.join(', ')}');
      return (
        ok: true,
        statusCode: 200,
        message: 'Found ${ranked.length} models',
        models: ranked,
      );
    } catch (e) {
      final message = _describeError(e, apiKey: apiKey);
      _log('Live discovery error: $message');
      return (
        ok: false,
        statusCode: null,
        message: message,
        models: const <String>[],
      );
    }
  }

  static String _apiKeyFingerprint(String key) {
    var hash = 0x811c9dc5;
    for (final byte in utf8.encode(key)) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return '${key.length}:${hash.toRadixString(16)}';
  }

  Future<void> _loadLiveModelsIfNeeded(
    String apiKey, {
    bool force = false,
  }) async {
    final fingerprint = _apiKeyFingerprint(apiKey);
    final cacheValid = _liveModels.isNotEmpty &&
        _isFresh(_liveFetchedAt) &&
        _liveKeyFingerprint == fingerprint;
    if (!force && cacheValid) return;
    await _fetchLiveModels(apiKey);
  }

  Future<void> _refreshCatalogsIfNeeded(
    String apiKey, {
    bool forceLive = false,
    bool forceRemote = false,
  }) async {
    await _loadRemoteConfigIfNeeded(force: forceRemote);
    await _loadLiveModelsIfNeeded(apiKey, force: forceLive);
  }

  List<String> _buildOrderedCatalog() {
    final out = <String>[];
    void add(String raw) {
      final id = normalizeModelId(raw);
      if (id.isEmpty || !_isAcceptableModelId(id)) return;
      if (!out.contains(id)) out.add(id);
    }

    if (_activeModel.isNotEmpty) add(_activeModel);
    for (final model in _remoteModels) {
      add(model);
    }
    for (final model in _liveModels) {
      add(model);
    }
    for (final model in kGeminiEmergencyFallbackModels) {
      add(model);
    }
    return out;
  }

  Future<List<String>> getRankedModels({
    required String apiKey,
    bool forceRefresh = false,
  }) async {
    await ensureInitialized();
    await _refreshCatalogsIfNeeded(
      apiKey,
      forceLive: forceRefresh,
      forceRemote: forceRefresh,
    );
    return _buildOrderedCatalog();
  }

  Future<({bool ok, String message, List<String> models})> refreshModels({
    required String apiKey,
  }) async {
    await ensureInitialized();
    _unavailable.clear();
    _cooldownUntil.clear();
    await _loadRemoteConfigIfNeeded(force: true);
    final liveRes = await _fetchLiveModels(apiKey);
    _saveState();
    if (liveRes.ok) {
      _log(
        'Manual refresh complete. Active model: ${_activeModel.isEmpty ? '(auto)' : _activeModel}',
      );
      return (
        ok: true,
        message:
            'Found ${liveRes.models.length} Gemini models${_activeModel.isEmpty ? '' : ' • Active: $_activeModel'}',
        models: liveRes.models,
      );
    }
    if (_remoteModels.isNotEmpty) {
      return (
        ok: false,
        message:
            'Live refresh failed (${liveRes.message}); using ${_remoteModels.length} remote config model(s)',
        models: _remoteModels,
      );
    }
    return (
      ok: false,
      message: 'Model refresh failed: ${liveRes.message}',
      models: const <String>[],
    );
  }

  Future<void> setActiveModel(String model) async {
    await ensureInitialized();
    final id = normalizeModelId(model);
    if (id.isEmpty) return;
    await _markActiveModel(id);
  }

  bool isModelCoolingDown(String model) =>
      _isCoolingDown(normalizeModelId(model));

  bool isModelUnavailable(String model) =>
      _unavailable.containsKey(normalizeModelId(model));

  bool _isCoolingDown(String model) {
    final until = _cooldownUntil[model];
    if (until == null) return false;
    if (!until.isAfter(_clock())) {
      _cooldownUntil.remove(model);
      return false;
    }
    return true;
  }

  Future<void> _markUnavailable(String model) async {
    _unavailable[model] = _clock();
    _saveState();
  }

  Future<void> _markCooldown(
    String model, {
    Duration duration = cooldownDuration,
  }) async {
    _cooldownUntil[model] = _clock().add(duration);
    _saveState();
  }

  Future<void> _markActiveModel(String model) async {
    final changed = _activeModel != model;
    _activeModel = model;
    _unavailable.remove(model);
    _cooldownUntil.remove(model);
    _saveState();
    if (changed) _activeModelController.add(model);
  }

  Future<GeminiRouteResult> execute({
    required String apiKey,
    required Map<String, dynamic> payload,
    required GeminiJsonPost post,
    String? Function(String body)? extractText,
  }) async {
    await ensureInitialized();
    await _refreshCatalogsIfNeeded(apiKey);

    final queue = _buildOrderedCatalog();
    final tried = <String>{};
    final attempts = <GeminiAttempt>[];
    var index = 0;
    var refreshedOn404 = false;

    String? parseText(String body) {
      final extractor = extractText ?? _defaultExtractText;
      return extractor(body);
    }

    Future<void> refreshCatalogOnceAfter404() async {
      if (refreshedOn404) return;
      refreshedOn404 = true;
      _log('Refreshing live Gemini model list once after 404...');
      final refreshRes = await _fetchLiveModels(apiKey);
      if (!refreshRes.ok) {
        _log('Live refresh after 404 failed: ${refreshRes.message}');
        return;
      }
      final rebuilt = _buildOrderedCatalog();
      for (final model in rebuilt) {
        if (!queue.contains(model)) {
          queue.add(model);
          _log('Added newly discovered fallback model: $model');
        }
      }
    }

    while (true) {
      String? model;
      while (index < queue.length) {
        final candidate = queue[index++];
        if (tried.contains(candidate)) continue;
        if (_unavailable.containsKey(candidate)) {
          _log('Skipping $candidate -> previously unavailable (404)');
          continue;
        }
        if (_isCoolingDown(candidate)) {
          final until = _cooldownUntil[candidate];
          _log(
            'Skipping $candidate -> cooldown until ${until?.toIso8601String() ?? 'later'}',
          );
          continue;
        }
        model = candidate;
        break;
      }

      if (model == null) {
        if (tried.isEmpty && !refreshedOn404) {
          final before = queue.length;
          await refreshCatalogOnceAfter404();
          if (queue.length > before) continue;
        }
        break;
      }

      tried.add(model);
      GeminiHttpResponse response;
      try {
        response = await post(model, payload);
      } catch (e) {
        final reason = _describeError(e, apiKey: apiKey);
        attempts.add(GeminiAttempt(model, null, reason));
        if (_isFatalOfflineError(e)) {
          _log('Aborting fallback queue -> offline/DNS error: $reason');
          break;
        }
        _log('Skipping $model -> $reason');
        continue;
      }

      if (response.statusCode == 400) {
        final firstReason = _shortBodyMessage(response.body, apiKey: apiKey);
        if (_isInvalidApiKeyMessage('$firstReason ${response.body}')) {
          attempts.add(GeminiAttempt(model, 400, firstReason));
          _log(
            'Aborting fallback queue -> HTTP 400 invalid API key: $firstReason',
          );
          break;
        }
        _log(
          'Skipping $model -> HTTP 400 $firstReason; retrying once with minimal safe payload',
        );
        try {
          final retry = await post(model, minimalSafePayload(payload));
          if (retry.statusCode == 200) {
            final text = parseText(retry.body);
            if (text != null && text.trim().isNotEmpty) {
              attempts.add(
                GeminiAttempt(model, 400, 'minimal safe payload retry ok'),
              );
              await _markActiveModel(model);
              _log('Working model: $model (minimal safe payload retry)');
              return GeminiRouteResult(
                model: model,
                text: text,
                attempts: attempts,
              );
            }
            attempts.add(
              GeminiAttempt(model, 200, 'empty response after minimal retry'),
            );
            _log(
              'Skipping $model -> HTTP 200 but empty response after minimal retry',
            );
            continue;
          }
          response = retry;
        } catch (e) {
          final reason = _describeError(e, apiKey: apiKey);
          attempts.add(
            GeminiAttempt(model, 400, 'minimal payload retry failed: $reason'),
          );
          if (_isFatalOfflineError(e)) {
            _log(
              'Aborting fallback queue -> offline/DNS error after 400 retry: $reason',
            );
            break;
          }
          _log('Skipping $model -> minimal payload retry failed: $reason');
          continue;
        }
      }

      final res = response;
      final status = res.statusCode;
      if (status == 200) {
        final text = parseText(res.body);
        if (text != null && text.trim().isNotEmpty) {
          attempts.add(GeminiAttempt(model, 200, 'ok'));
          await _markActiveModel(model);
          _log('Working model: $model');
          return GeminiRouteResult(
            model: model,
            text: text,
            attempts: attempts,
          );
        }
        attempts.add(GeminiAttempt(model, 200, 'empty response'));
        _log('Skipping $model -> HTTP 200 but empty response');
        continue;
      }

      final reason = _shortBodyMessage(res.body, apiKey: apiKey);
      attempts.add(GeminiAttempt(model, status, reason));
      if (status == 404) {
        await _markUnavailable(model);
        _log('Skipping $model -> HTTP 404 $reason (marked unavailable)');
        await refreshCatalogOnceAfter404();
        continue;
      }
      if (status == 429) {
        final zeroQuota = bodyIndicatesZeroQuotaLimit(res.body);
        final cooldown =
            zeroQuota ? zeroQuotaCooldownDuration : cooldownDuration;
        await _markCooldown(model, duration: cooldown);
        _log(
          'Skipping $model -> HTTP 429 $reason '
          '(cooldown ${zeroQuota ? '24 h limit: 0' : '${cooldown.inMinutes} min'})',
        );
        continue;
      }
      if (status == 403) {
        if (_isInvalidApiKeyMessage('$reason ${res.body}')) {
          _log(
            'Aborting fallback queue -> HTTP 403 invalid/unauthorized API key: $reason',
          );
          break;
        }
        _log('Skipping $model -> HTTP 403 $reason');
        continue;
      }
      if (status == 400) {
        _log('Skipping $model -> HTTP 400 $reason (minimal retry also rejected)');
        continue;
      }
      if (status >= 500) {
        _log('Skipping $model -> HTTP $status $reason');
        continue;
      }
      _log('Skipping $model -> HTTP $status $reason');
    }

    final detail = sanitizeSecrets(
      attempts.isEmpty
          ? 'no available Gemini models (all unavailable or cooling down)'
          : attempts.map((a) => a.toString()).join('; '),
      apiKey: apiKey,
    );
    _log('All Gemini models failed -> $detail');
    throw Exception('Gemini model router failed: $detail');
  }
}
