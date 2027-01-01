import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../lib/data/gemini_models.dart';
import '../lib/services/gemini_model_router.dart';
import '../lib/services/gemini_tool_payload.dart';

int _checks = 0;

void _expect(bool condition, String message) {
  _checks++;
  if (!condition) throw StateError('FAILED: $message');
}

String _modelsBody(List<String> ids, {bool includeNonGenerate = false}) {
  final models = <Map<String, dynamic>>[
    for (final id in ids)
      {
        'name': 'models/$id',
        'supportedGenerationMethods': ['generateContent'],
      },
  ];
  if (includeNonGenerate) {
    models.add({
      'name': 'models/gemini-9.9-flash-embedding-only',
      'supportedGenerationMethods': ['embedContent'],
    });
  }
  return jsonEncode({'models': models});
}

String _okText(String text) => jsonEncode({
      'candidates': [
        {
          'content': {
            'parts': [
              {'text': text},
            ],
          },
        },
      ],
    });

Future<void> main() async {
  final tempRoot = await Directory.systemTemp.createTemp('gemini_router_selftest_');
  final originalRemoteUrl = GeminiModelRouter.remoteModelConfigUrl;
  try {
    await _testRankingAndFiltering();
    await _test404MarksUnavailableRefreshesOnceAndPersists(tempRoot);
    await _test429CooldownSkipsImmediatelyAndExpires(tempRoot);
    await _test429ZeroLimitUses24HourCooldown(tempRoot);
    await _test400MinimalPayloadRetry();
    await _test403AndServerAndTimeoutFallbacks();
    await _testOfflineDnsAndInvalidApiKeyFailFast(tempRoot);
    await _testDiscoveryHeaderAndPagination();
    await _testRemoteConfigCacheAndPlaceholderSkip(tempRoot);
    await _testEmergencyFallbackAndDiscoveryFailure();
    await _testLegacyPreferenceMigration(tempRoot);
    await _testGeminiToolPayloadPreservation();
    // ignore: avoid_print
    print('GeminiModelRouter self-test passed ($_checks checks).');
  } finally {
    GeminiModelRouter.remoteModelConfigUrl = originalRemoteUrl;
    try {
      if (tempRoot.existsSync()) tempRoot.deleteSync(recursive: true);
    } catch (_) {}
  }
}

Future<void> _testRankingAndFiltering() async {
  final ranked = GeminiModelRouter.rankModels([
    'models/gemini-3.8-flash-preview',
    'models/gemini-2.5-flash',
    'models/gemini-4-hydrogen',
    'models/gemini-helium',
    'models/gemini-3.9-helium-preview',
    'models/gemini-3.8-flash',
    'models/gemini-3.5-flash-lite',
    'models/gemini-3.9-flash-preview',
    'models/gemini-2.5-pro',
    'models/gemini-3.8-flash-image',
    'models/gemini-3.8-flash-tts',
    'models/gemini-3.8-flash-live',
    'models/gemini-3.8-nano-banana',
    'models/gemini-3.8-flash-audio',
    'models/gemini-3.8-transcribe',
    'models/gemini-3.8-omni',
    'models/gemini-3.8-lyria',
    'models/gemini-3.8-genie',
    'models/gemini-3.8-embedding',
    'models/gemini-3.8-decision',
    'models/gemini-3.8-robotics',
    'models/gemini-3.8-research',
    'models/gemini-3.8-carbon',
  ]);

  _expect(
    ranked.take(5).toList().join(',') ==
        'gemini-helium,gemini-4-hydrogen,gemini-3.8-flash,gemini-2.5-flash,gemini-3.5-flash-lite',
    'stable helium/hydrogen/flash/flash-lite versions rank first (got ${ranked.join(', ')})',
  );
  final firstPreview = ranked.indexWhere((m) => m.contains('preview'));
  final lastStable = ranked.lastIndexWhere((m) => !m.contains('preview'));
  _expect(firstPreview > lastStable, 'preview models rank below stable models');
  _expect(
    ranked.indexOf('gemini-3.9-flash-preview') <
        ranked.indexOf('gemini-3.8-flash-preview'),
    'newer preview version ranks before older preview',
  );
  _expect(
    ranked.indexOf('gemini-3.9-helium-preview') <
        ranked.indexOf('gemini-3.9-flash-preview'),
    'preview helium still outranks preview flash',
  );
  for (final token in GeminiModelRouter.excludedModelTokens) {
    _expect(
      !ranked.any((m) => m.toLowerCase().contains(token)),
      'excluded token "$token" removed from ranked list',
    );
  }

  final fromArray = GeminiModelRouter.extractRemoteModelIds(
    jsonDecode('["models/gemini-4-hydrogen", "gemini-3.8-flash"]'),
  );
  _expect(
    fromArray.join(',') == 'gemini-4-hydrogen,gemini-3.8-flash',
    'remote config accepts JSON array',
  );
  final fromObject = GeminiModelRouter.extractRemoteModelIds(
    jsonDecode(
      '{"preferredModels":["gemini-4-hydrogen",{"id":"gemini-3.8-flash"}]}',
    ),
  );
  _expect(
    fromObject.join(',') == 'gemini-4-hydrogen,gemini-3.8-flash',
    'remote config accepts object array/map items',
  );
  final fromMap = GeminiModelRouter.extractRemoteModelIds(
    jsonDecode('{"gemini-4-hydrogen":true,"gemini-3.8-flash":true,"bad":false}'),
  );
  _expect(
    fromMap.join(',') == 'gemini-4-hydrogen,gemini-3.8-flash',
    'remote config accepts object model map',
  );
  _expect(
    GeminiModelRouter.minimalSafePayload({
      'contents': [
        {'parts': []}
      ],
      'generationConfig': {
        'temperature': 0.2,
        'maxOutputTokens': 64,
        'thinkingConfig': {'thinkingLevel': 'minimal'},
      },
    })['generationConfig']
        is Map,
    'minimal safe payload keeps safe generationConfig fields',
  );
  final minimal = GeminiModelRouter.minimalSafePayload({
    'contents': [
      {'parts': []}
    ],
    'generationConfig': {
      'temperature': 0.2,
      'thinkingConfig': {'thinkingLevel': 'minimal'},
    },
  });
  _expect(
    !(minimal['generationConfig'] as Map).containsKey('thinkingConfig'),
    'minimal safe payload strips optional thinkingConfig',
  );
}

Future<void> _test404MarksUnavailableRefreshesOnceAndPersists(
  Directory tempRoot,
) async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = Directory(p.join(tempRoot.path, 't404'))..createSync();
  final statePath = p.join(appDir.path, 'gemini_model_router.json');
  var discoveryCalls = 0;
  final postCalls = <String>[];
  final router = GeminiModelRouter(
    stateFilePath: statePath,
    modelsGet: (_, {Map<String, String>? headers}) async {
      discoveryCalls++;
      return (
        statusCode: 200,
        body: _modelsBody(
          ['gemini-3.8-flash', 'gemini-3.5-flash-lite', 'gemini-2.5-flash'],
          includeNonGenerate: true,
        ),
      );
    },
  );

  final res = await router.execute(
    apiKey: 'test-key',
    payload: const {
      'contents': [
        {
          'parts': [
            {'text': 'hello'}
          ]
        }
      ],
    },
    post: (model, _) async {
      postCalls.add(model);
      if (model == 'gemini-3.8-flash') {
        return (statusCode: 404, body: '{"error":{"message":"not found"}}');
      }
      return (statusCode: 200, body: _okText('answer from $model'));
    },
  );

  _expect(postCalls.first == 'gemini-3.8-flash', 'first ranked model tried first');
  _expect(postCalls.length == 2, '404 falls back to next model immediately');
  _expect(res.model == 'gemini-2.5-flash', 'next ranked model answered');
  _expect(router.isModelUnavailable('gemini-3.8-flash'), '404 marked unavailable');
  _expect(res.attempts.first.statusCode == 404, '404 recorded in attempts');
  _expect(discoveryCalls == 2, 'live model list refreshed once after 404');
  _expect(router.activeModel == 'gemini-2.5-flash', 'working model persisted as active');
  final state = jsonDecode(File(statePath).readAsStringSync()) as Map;
  _expect(
    (state['unavailable'] as Map).containsKey('gemini-3.8-flash'),
    'unavailable marker persisted to JSON cache',
  );
  _expect(state['activeModel'] == 'gemini-2.5-flash', 'active model persisted to JSON cache');

  final secondPostCalls = <String>[];
  final second = await router.execute(
    apiKey: 'test-key',
    payload: const {
      'contents': [
        {
          'parts': [
            {'text': 'again'}
          ]
        }
      ],
    },
    post: (model, _) async {
      secondPostCalls.add(model);
      return (statusCode: 200, body: _okText('ok'));
    },
  );
  _expect(second.model == 'gemini-2.5-flash', 'saved active model tried first next time');
  _expect(!secondPostCalls.contains('gemini-3.8-flash'), 'unavailable model skipped on next request');
  _expect(discoveryCalls == 2, '24h live cache prevents extra discovery fetch');
}

Future<void> _test429CooldownSkipsImmediatelyAndExpires(
  Directory tempRoot,
) async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = Directory(p.join(tempRoot.path, 't429'))..createSync();
  final statePath = p.join(appDir.path, 'gemini_model_router.json');
  var now = DateTime(2026, 1, 1, 12);
  final firstCalls = <String>[];
  final router = GeminiModelRouter(
    stateFilePath: statePath,
    clock: () => now,
    modelsGet: (_, {Map<String, String>? headers}) async => (
      statusCode: 200,
      body: _modelsBody(['gemini-3.8-flash', 'gemini-3.5-flash-lite', 'gemini-2.5-flash']),
    ),
  );

  final res = await router.execute(
    apiKey: 'test-key',
    payload: const {
      'contents': [
        {
          'parts': [
            {'text': 'hi'}
          ]
        }
      ],
    },
    post: (model, _) async {
      firstCalls.add(model);
      if (model == 'gemini-3.8-flash') {
        return (statusCode: 429, body: '{"error":{"message":"quota exceeded"}}');
      }
      return (statusCode: 200, body: _okText('ok'));
    },
  );
  _expect(firstCalls.take(2).toList().join(',') == 'gemini-3.8-flash,gemini-2.5-flash',
      '429 falls back immediately to next ranked model');
  _expect(res.model == 'gemini-2.5-flash', 'fallback model answered after 429');
  _expect(router.isModelCoolingDown('gemini-3.8-flash'), '429 model enters cooldown');
  _expect(res.attempts.first.statusCode == 429, '429 recorded in attempts');
  final state = jsonDecode(File(statePath).readAsStringSync()) as Map;
  _expect(
    (state['cooldowns'] as Map).containsKey('gemini-3.8-flash'),
    'cooldown timestamp persisted to cache',
  );

  // Next request: active model (2.5) returns 404; the cooling 3.8 must be
  // skipped without an HTTP call and an emergency/next model must answer.
  final secondCalls = <String>[];
  final second = await router.execute(
    apiKey: 'test-key',
    payload: const {
      'contents': [
        {
          'parts': [
            {'text': 'hi again'}
          ]
        }
      ],
    },
    post: (model, _) async {
      secondCalls.add(model);
      if (model == 'gemini-2.5-flash') {
        return (statusCode: 404, body: '{"error":{"message":"gone"}}');
      }
      return (statusCode: 200, body: _okText('recovered'));
    },
  );
  _expect(!secondCalls.contains('gemini-3.8-flash'), 'cooling model skipped without HTTP call');
  _expect(second.model != 'gemini-2.5-flash', 'second request recovered on another model');

  now = now.add(const Duration(minutes: 9));
  _expect(!router.isModelCoolingDown('gemini-3.8-flash'), 'cooldown expires after ~8 minutes');
}

Future<void> _test400MinimalPayloadRetry() async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = await Directory.systemTemp.createTemp('gemini_router_400_');
  try {
    final statePath = p.join(appDir.path, 'state.json');
    final postCalls = <Map<String, dynamic>>[];
    final router = GeminiModelRouter(
      stateFilePath: statePath,
      modelsGet: (_, {Map<String, String>? headers}) async => (
        statusCode: 200,
        body: _modelsBody(['gemini-3.8-flash']),
      ),
    );
    final payload = <String, dynamic>{
      'systemInstruction': {
        'parts': [
          {'text': 'sys'}
        ]
      },
      'contents': [
        {
          'parts': [
            {'text': 'hello'}
          ]
        }
      ],
      'tools': [
        {'functionDeclarations': []}
      ],
      'generationConfig': {
        'temperature': 0.2,
        'responseMimeType': 'application/json',
        'thinkingConfig': {'thinkingLevel': 'minimal'},
      },
    };
    final res = await router.execute(
      apiKey: 'test-key',
      payload: payload,
      post: (model, p) async {
        postCalls.add(Map<String, dynamic>.from(p));
        final gc = p['generationConfig'] as Map?;
        if (gc != null && gc.containsKey('thinkingConfig')) {
          return (
            statusCode: 400,
            body: '{"error":{"message":"thinking_level minimal unsupported"}}',
          );
        }
        return (statusCode: 200, body: _okText('minimal retry ok'));
      },
    );
    _expect(postCalls.length == 2, '400 retried exactly once on same model');
    _expect(
      (postCalls[0]['generationConfig'] as Map).containsKey('thinkingConfig'),
      'first attempt sent original optional config',
    );
    _expect(
      !(postCalls[1]['generationConfig'] as Map).containsKey('thinkingConfig'),
      'retry stripped unsupported optional config',
    );
    _expect(
      postCalls[1]['contents'] != null &&
          postCalls[1]['systemInstruction'] != null &&
          postCalls[1]['tools'] != null,
      'minimal safe payload kept contents, system instruction and tools',
    );
    _expect(res.text == 'minimal retry ok', 'minimal payload retry succeeded');
    _expect(
      res.attempts.single.statusCode == 400,
      'attempt log records initial 400 and retry success',
    );
  } finally {
    if (appDir.existsSync()) appDir.deleteSync(recursive: true);
  }
}

Future<void> _test403AndServerAndTimeoutFallbacks() async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = await Directory.systemTemp.createTemp('gemini_router_matrix_');
  try {
    final statePath = p.join(appDir.path, 'state.json');
    final router = GeminiModelRouter(
      stateFilePath: statePath,
      modelsGet: (_, {Map<String, String>? headers}) async => (
        statusCode: 200,
        body: _modelsBody([
          'gemini-4-hydrogen',
          'gemini-3.8-flash',
          'gemini-2.5-flash',
          'gemini-3.5-flash-lite',
        ]),
      ),
    );
    final called = <String>[];
    final res = await router.execute(
      apiKey: 'test-key',
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'hello'}
            ]
          }
        ],
      },
      post: (model, _) async {
        called.add(model);
        switch (model) {
          case 'gemini-4-hydrogen':
            return (statusCode: 403, body: '{"error":{"message":"forbidden"}}');
          case 'gemini-3.8-flash':
            return (statusCode: 503, body: '{"error":{"message":"unavailable"}}');
          case 'gemini-2.5-flash':
            throw TimeoutException('simulated timeout');
          default:
            return (statusCode: 200, body: _okText('final fallback ok'));
        }
      },
    );
    _expect(
      called.join(',') ==
          'gemini-4-hydrogen,gemini-3.8-flash,gemini-2.5-flash,gemini-3.5-flash-lite',
      '403, 5xx and timeout each fall back to next model',
    );
    _expect(res.model == 'gemini-3.5-flash-lite', 'last model in queue answered');
    _expect(res.attempts.length == 4, 'all skipped statuses logged in attempts');
    _expect(res.attempts[0].statusCode == 403, '403 recorded');
    _expect(res.attempts[1].statusCode == 503, '5xx recorded');
    _expect(res.attempts[2].statusCode == null && res.attempts[2].reason.contains('timeout'),
        'timeout recorded');
  } finally {
    if (appDir.existsSync()) appDir.deleteSync(recursive: true);
  }
}

Future<void> _testRemoteConfigCacheAndPlaceholderSkip(
  Directory tempRoot,
) async {
  final original = GeminiModelRouter.remoteModelConfigUrl;
  try {
    // Placeholder/invalid URLs are ignored safely.
    GeminiModelRouter.remoteModelConfigUrl = 'https://example.com/models.json';
    var remoteCalls = 0;
    final ignoredDir = Directory(p.join(tempRoot.path, 'tremote_ignored'))..createSync();
    final ignoredRouter = GeminiModelRouter(
      stateFilePath: p.join(ignoredDir.path, 'state.json'),
      remoteGet: (_, {Map<String, String>? headers}) async {
        remoteCalls++;
        return (statusCode: 200, body: '["gemini-9-hydrogen"]');
      },
      modelsGet: (_, {Map<String, String>? headers}) async => (
        statusCode: 200,
        body: _modelsBody(['gemini-3.8-flash']),
      ),
    );
    await ignoredRouter.getRankedModels(apiKey: 'k');
    _expect(remoteCalls == 0, 'placeholder remote URL skipped without HTTP call');

    GeminiModelRouter.remoteModelConfigUrl = 'https://router.test/config.json';
    var now = DateTime(2026, 2, 1, 9);
    var remoteFetchCalls = 0;
    var discoveryCalls = 0;
    final appDir = Directory(p.join(tempRoot.path, 'tremote'))..createSync();
    final router = GeminiModelRouter(
      stateFilePath: p.join(appDir.path, 'state.json'),
      clock: () => now,
      remoteGet: (_, {Map<String, String>? headers}) async {
        remoteFetchCalls++;
        return (
          statusCode: 200,
          body: '{"preferredModels":["models/gemini-9-hydrogen","gemini-3.8-flash","gemini-3.8-flash-image"]}',
        );
      },
      modelsGet: (_, {Map<String, String>? headers}) async {
        discoveryCalls++;
        return (
          statusCode: 200,
          body: _modelsBody(['gemini-3.8-flash', 'gemini-2.5-flash']),
        );
      },
    );
    final firstCalls = <String>[];
    await router.execute(
      apiKey: 'api-key-one',
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'hi'}
            ]
          }
        ],
      },
      post: (model, _) async {
        firstCalls.add(model);
        return (statusCode: 200, body: _okText('ok'));
      },
    );
    _expect(firstCalls.single == 'gemini-9-hydrogen', 'remote preferred model tried first');
    _expect(remoteFetchCalls == 1, 'remote config fetched once');
    _expect(discoveryCalls == 1, 'live discovery fetched once');
    final models = await router.getRankedModels(apiKey: 'api-key-one');
    _expect(!models.contains('gemini-3.8-flash-image'), 'excluded model filtered from remote config');
    _expect(remoteFetchCalls == 1, 'remote config cached within 24h');
    _expect(discoveryCalls == 1, 'live discovery cached within 24h');

    now = now.add(const Duration(hours: 25));
    await router.execute(
      apiKey: 'api-key-one',
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'later'}
            ]
          }
        ],
      },
      post: (_, __) async => (statusCode: 200, body: _okText('ok')),
    );
    _expect(remoteFetchCalls == 2, 'remote config refreshed after 24h cache expiry');
    _expect(discoveryCalls == 2, 'live discovery refreshed after 24h cache expiry');
  } finally {
    GeminiModelRouter.remoteModelConfigUrl = original;
  }
}

Future<void> _testEmergencyFallbackAndDiscoveryFailure() async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = await Directory.systemTemp.createTemp('gemini_router_emerg_');
  try {
    final calls = <String>[];
    final router = GeminiModelRouter(
      stateFilePath: p.join(appDir.path, 'state.json'),
      modelsGet: (_, {Map<String, String>? headers}) async => throw const SocketException('offline'),
    );
    final res = await router.execute(
      apiKey: 'test-key',
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'hi'}
            ]
          }
        ],
      },
      post: (model, _) async {
        calls.add(model);
        return (statusCode: 200, body: _okText('emergency ok'));
      },
    );
    _expect(calls.single == kGeminiEmergencyFallbackModels.first,
        'discovery failure uses emergency fallback order');
    _expect(res.model == kGeminiEmergencyFallbackModels.first,
        'emergency fallback model answered');
  } finally {
    if (appDir.existsSync()) appDir.deleteSync(recursive: true);
  }
}

Future<void> _testLegacyPreferenceMigration(Directory tempRoot) async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final legacyId = ['gemini', '2.0', 'flash'].join('-');
  final appDir = Directory(p.join(tempRoot.path, 'tmigrate'))..createSync();
  final hfDir = Directory(p.join(appDir.path, 'hyperframes'))..createSync();
  final statePath = p.join(appDir.path, 'gemini_model_router.json');
  File(statePath).writeAsStringSync(jsonEncode({'activeModel': legacyId}));
  File(p.join(appDir.path, 'ai_settings.json')).writeAsStringSync(
    jsonEncode({'geminiApiKey': 'key', 'geminiModel': legacyId}),
  );
  File(p.join(appDir.path, 'agent_prefs.json')).writeAsStringSync(
    jsonEncode({'lang': 'en', 'activeModel': legacyId}),
  );
  File(p.join(hfDir.path, 'pro_settings.json')).writeAsStringSync(
    jsonEncode({'aiModelId': legacyId}),
  );

  final router = GeminiModelRouter(stateFilePath: statePath);
  await router.ensureInitialized();

  _expect(router.activeModel == kGeminiFlashModel,
      'retired saved active model migrated to current model');
  _expect(
    (jsonDecode(File(statePath).readAsStringSync()) as Map)['activeModel'] ==
        kGeminiFlashModel,
    'migrated active model persisted to state file',
  );
  for (final file in [
    File(p.join(appDir.path, 'ai_settings.json')),
    File(p.join(appDir.path, 'agent_prefs.json')),
    File(p.join(hfDir.path, 'pro_settings.json')),
  ]) {
    final text = file.readAsStringSync();
    _expect(!text.contains(legacyId), '${p.basename(file.path)} no longer contains retired model');
    _expect(text.contains(kGeminiFlashModel), '${p.basename(file.path)} migrated to current model');
  }
}

Future<void> _test429ZeroLimitUses24HourCooldown(Directory tempRoot) async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir = Directory(p.join(tempRoot.path, 't429_zero'))..createSync();
  final statePath = p.join(appDir.path, 'state.json');
  var now = DateTime(2026, 3, 1, 10);
  final calls = <String>[];
  final router = GeminiModelRouter(
    stateFilePath: statePath,
    clock: () => now,
    modelsGet: (_, {Map<String, String>? headers}) async => (
      statusCode: 200,
      body: _modelsBody(['gemini-3.8-flash', 'gemini-2.5-flash']),
    ),
  );
  final res = await router.execute(
    apiKey: 'quota-key',
    payload: const {
      'contents': [
        {
          'parts': [
            {'text': 'hello'}
          ]
        }
      ],
    },
    post: (model, _) async {
      calls.add(model);
      if (model == 'gemini-3.8-flash') {
        return (
          statusCode: 429,
          body: jsonEncode({
            'error': {
              'code': 429,
              'message': 'Quota exceeded for free tier',
              'details': [
                {
                  'violations': [
                    {'quotaId': 'GenerateRequestsPerDayPerProjectPerModel-FreeTier'}
                  ],
                  'limit': 0,
                }
              ],
            },
          }),
        );
      }
      return (statusCode: 200, body: _okText('fallback after zero quota'));
    },
  );
  _expect(calls.join(',') == 'gemini-3.8-flash,gemini-2.5-flash',
      'limit: 0 quota response still falls back immediately');
  _expect(res.model == 'gemini-2.5-flash', 'fallback answered after zero quota');
  _expect(router.isModelCoolingDown('gemini-3.8-flash'),
      'limit: 0 model enters cooldown');
  final state = jsonDecode(File(statePath).readAsStringSync()) as Map;
  final untilMs = (state['cooldowns'] as Map)['gemini-3.8-flash'] as int;
  final until = DateTime.fromMillisecondsSinceEpoch(untilMs);
  _expect(until.difference(now) == const Duration(hours: 24),
      'limit: 0 applies an exact 24-hour cooldown');

  now = now.add(const Duration(minutes: 9));
  _expect(router.isModelCoolingDown('gemini-3.8-flash'),
      'limit: 0 cooldown is still active after 9 minutes');
  now = now.add(const Duration(hours: 24));
  _expect(!router.isModelCoolingDown('gemini-3.8-flash'),
      'limit: 0 cooldown expires after 24 hours');
  _expect(
    GeminiModelRouter.bodyIndicatesZeroQuotaLimit('{"error":{"details":[{"limit":"0"}]}}'),
    'zero quota detector handles string limit',
  );
  _expect(
    !GeminiModelRouter.bodyIndicatesZeroQuotaLimit('{"error":{"message":"rate limited"}}'),
    'regular 429 is not treated as zero quota',
  );
}

Future<void> _testOfflineDnsAndInvalidApiKeyFailFast(Directory tempRoot) async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  const secret = 'super-secret-api-key-123';
  final models = ['gemini-helium', 'gemini-4-hydrogen', 'gemini-3.8-flash'];

  final offlineDir = Directory(p.join(tempRoot.path, 'toffline'))..createSync();
  final offlineCalls = <String>[];
  final offlineRouter = GeminiModelRouter(
    stateFilePath: p.join(offlineDir.path, 'state.json'),
    modelsGet: (_, {Map<String, String>? headers}) async => (
      statusCode: 200,
      body: _modelsBody(models),
    ),
  );
  String? offlineError;
  try {
    await offlineRouter.execute(
      apiKey: secret,
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'hello'}
            ]
          }
        ],
      },
      post: (model, _) async {
        offlineCalls.add(model);
        throw const SocketException(
          'Failed host lookup: generativelanguage.googleapis.com '
          '(https://generativelanguage.googleapis.com/v1beta/models?key=$secret)',
        );
      },
    );
  } catch (e) {
    offlineError = e.toString();
  }
  _expect(offlineError != null, 'offline DNS error is surfaced');
  _expect(offlineCalls.length == 1,
      'clear offline/DNS error aborts fallback queue immediately');
  _expect(!offlineError!.contains(secret),
      'API key is redacted from offline error details');
  _expect(offlineError.contains('[REDACTED]'),
      'redaction marker present in sanitized error');

  final keyDir = Directory(p.join(tempRoot.path, 'tkey403'))..createSync();
  final keyCalls = <String>[];
  final badKeyRouter = GeminiModelRouter(
    stateFilePath: p.join(keyDir.path, 'state.json'),
    modelsGet: (_, {Map<String, String>? headers}) async => (
      statusCode: 200,
      body: _modelsBody(models),
    ),
  );
  String? keyError;
  try {
    await badKeyRouter.execute(
      apiKey: secret,
      payload: const {
        'contents': [
          {
            'parts': [
              {'text': 'hello'}
            ]
          }
        ],
      },
      post: (model, _) async {
        keyCalls.add(model);
        return (
          statusCode: 403,
          body: jsonEncode({
            'error': {
              'code': 403,
              'message': 'Permission denied. key=$secret',
              'status': 'PERMISSION_DENIED',
              'details': [
                {'reason': 'API_KEY_INVALID'}
              ],
            },
          }),
        );
      },
    );
  } catch (e) {
    keyError = e.toString();
  }
  _expect(keyError != null, 'invalid API key 403 is surfaced');
  _expect(keyCalls.length == 1,
      'invalid/unauthorized API-key 403 aborts fallback queue immediately');
  _expect(!keyError!.contains(secret),
      'API key is redacted from 403 error details');
}

Future<void> _testDiscoveryHeaderAndPagination() async {
  GeminiModelRouter.remoteModelConfigUrl = '';
  final appDir =
      await Directory.systemTemp.createTemp('gemini_router_pages_');
  try {
    final seenUris = <Uri>[];
    final seenHeaders = <Map<String, String>?>[];
    const secret = 'pagination-secret-key';
    final router = GeminiModelRouter(
      stateFilePath: p.join(appDir.path, 'state.json'),
      modelsGet: (uri, {Map<String, String>? headers}) async {
        seenUris.add(uri);
        seenHeaders.add(headers);
        if (!uri.queryParameters.containsKey('pageToken')) {
          return (
            statusCode: 200,
            body: jsonEncode({
              'models': [
                {
                  'name': 'models/gemini-3.8-flash',
                  'supportedGenerationMethods': ['generateContent'],
                }
              ],
              'nextPageToken': 'page-2-token',
            }),
          );
        }
        return (
          statusCode: 200,
          body: jsonEncode({
            'models': [
              {
                'name': 'models/gemini-helium',
                'supportedGenerationMethods': ['generateContent'],
              },
              {
                'name': 'models/gemini-3.5-flash-lite',
                'supportedGenerationMethods': ['generateContent'],
              }
            ],
          }),
        );
      },
    );
    final ranked = await router.getRankedModels(apiKey: secret);
    _expect(seenUris.length == 2,
        'GET /v1beta/models follows nextPageToken until final page');
    for (final uri in seenUris) {
      _expect(!uri.queryParameters.containsKey('key'),
          'GET /v1beta/models URI does not contain ?key=');
      _expect(!uri.toString().contains(secret),
          'API key is absent from discovery URL');
    }
    _expect(seenHeaders.every((h) => h?['x-goog-api-key'] == secret),
        'GET /v1beta/models sends x-goog-api-key header');
    _expect(seenUris[1].queryParameters['pageToken'] == 'page-2-token',
        'nextPageToken is sent as pageToken query parameter');
    _expect(ranked.first == 'gemini-helium',
        'models from all discovery pages are merged and ranked');
    _expect(ranked.contains('gemini-3.8-flash') &&
            ranked.contains('gemini-3.5-flash-lite'),
        'all paginated models discovered');
  } finally {
    if (appDir.existsSync()) appDir.deleteSync(recursive: true);
  }
}

Future<void> _testGeminiToolPayloadPreservation() async {
  final callLookup = <String, dynamic>{
    'functionCall': {
      'name': 'lookup',
      'args': {'q': 'a'},
    },
    'thought_signature': 'opaque-sig-A==',
  };
  final callWeather = <String, dynamic>{
    'functionCall': {
      'name': 'weather',
      'args': {'city': 'Lahore'},
    },
    'thoughtSignature': 'opaque-sig-B==',
  };
  final trailingPart = <String, dynamic>{
    'thoughtSignature': 'trailing-sig-C==',
    'extra': {'nested': true},
  };
  final responseWeather = <String, dynamic>{
    'functionResponse': {
      'name': 'weather',
      'response': {'tempC': 31},
    },
    'meta': 'keep-weather',
  };
  final responseLookup = <String, dynamic>{
    'functionResponse': {
      'name': 'lookup',
      'response': {'hits': 7},
    },
    'thought_signature': 'response-extra-sig',
  };
  final payload = <String, dynamic>{
    'contents': [
      {
        'role': 'user',
        'parts': [
          {'text': 'run both'},
        ],
      },
      {
        'role': 'model',
        'parts': [callLookup, callWeather, trailingPart],
      },
      {
        'role': 'user',
        'parts': [responseWeather, responseLookup],
      },
    ],
    'tools': [
      {
        'functionDeclarations': [
          {'name': 'lookup'},
          {'name': 'weather'},
        ],
      },
    ],
  };

  final hardened = GeminiToolPayload.hardenPayload(payload);
  final contents = hardened['contents'] as List;
  final modelParts = (contents[1]['parts'] as List);
  _expect(modelParts.length == 3, 'trailing thought part is preserved');
  _expect(jsonEncode(modelParts[0]) == jsonEncode(callLookup),
      'thought_signature stays verbatim on its original functionCall Part');
  _expect(jsonEncode(modelParts[1]) == jsonEncode(callWeather),
      'camelCase thoughtSignature stays verbatim on its original Part');
  _expect(jsonEncode(modelParts[2]) == jsonEncode(trailingPart),
      'trailing response Part with metadata is preserved verbatim');

  final responseParts = (contents[2]['parts'] as List);
  _expect(responseParts.length == 2, 'parallel responses retained');
  _expect(
    (responseParts[0]['functionResponse'] as Map)['name'] == 'lookup' &&
        (responseParts[1]['functionResponse'] as Map)['name'] == 'weather',
    'parallel functionResponses are reordered to match call order',
  );
  _expect(jsonEncode(responseParts[0]) == jsonEncode(responseLookup),
      'reordered response keeps its exact fields/signature');
  _expect(jsonEncode(responseParts[1]) == jsonEncode(responseWeather),
      'reordered response keeps its exact fields');
  _expect(jsonEncode(hardened['tools']) == jsonEncode(payload['tools']),
      'tools payload remains untouched');
  _expect(
    ((payload['contents'] as List)[2]['parts'] as List)[0]['functionResponse']
            ['name'] ==
        'weather',
    'hardening does not mutate the caller payload',
  );

  final mixedCall = <String, dynamic>{
    'functionCall': {
      'name': 'alpha',
      'args': {},
    },
    'thought_signature': 'mixed-call-sig',
  };
  final mixedResponse = <String, dynamic>{
    'functionResponse': {
      'name': 'alpha',
      'response': {'ok': true},
    },
    'thoughtSignature': 'mixed-response-sig',
  };
  final mixedTail = <String, dynamic>{'thought_signature': 'mixed-tail-sig'};
  final mixed = GeminiToolPayload.hardenPayload({
    'contents': [
      {
        'role': 'user',
        'parts': [
          mixedResponse,
          {'text': 'between'},
          mixedCall,
          mixedTail,
        ],
      },
    ],
  });
  final mixedParts =
      ((mixed['contents'] as List)[0]['parts'] as List);
  final firstCallIdx = mixedParts.indexWhere((p) => p is Map && p.containsKey('functionCall'));
  final lastResponseIdx = mixedParts.lastIndexWhere(
      (p) => p is Map && p.containsKey('functionResponse'));
  _expect(firstCallIdx >= 0 && lastResponseIdx > firstCallIdx,
      'all parallel functionCall parts precede all functionResponse parts');
  _expect(jsonEncode(mixedParts[firstCallIdx]) == jsonEncode(mixedCall),
      'mixed content preserves call thought_signature on original Part');
  _expect(jsonEncode(mixedParts[lastResponseIdx]) == jsonEncode(mixedResponse),
      'mixed content preserves response signature on original Part');
  _expect(
    mixedParts.any((p) => p is Map && p['thought_signature'] == 'mixed-tail-sig'),
    'mixed content preserves trailing trace Part',
  );

  final responseBody = jsonEncode({
    'candidates': [
      {
        'content': {
          'role': 'model',
          'parts': [callLookup, trailingPart],
        },
      },
    ],
  });
  final extracted = GeminiToolPayload.extractResponseParts(responseBody);
  _expect(extracted.length == 2, 'response Part extraction keeps all Parts');
  _expect(jsonEncode(extracted[0]) == jsonEncode(callLookup),
      'extracted functionCall keeps thought_signature verbatim');
  _expect(jsonEncode(extracted[1]) == jsonEncode(trailingPart),
      'extracted trailing Part keeps thought_signature verbatim');
}
