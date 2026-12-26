import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/editing_rule_book.dart';

/// Persistent local JSON repository for per-channel / per-client [EditingRuleBook] profiles.
/// Stored under `%LOCALAPPDATA%/FFmpegStudioPro/rule_books/<id>.json`.
class RuleBookService {
  static List<EditingRuleBook> _cache = [];
  static String _activeProfileId = 'default_channel';
  static bool _initialized = false;

  static Directory get ruleBooksDirectory {
    final base = Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['USERPROFILE'] ??
        Directory.systemTemp.path;
    final dir = Directory(p.join(base, 'FFmpegStudioPro', 'rule_books'));
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static File get _activeMetaFile =>
      File(p.join(ruleBooksDirectory.path, '_active_profile.json'));

  static File _bookFile(String id) {
    final safe = EditingRuleBook.slugifyProfileId(id);
    return File(p.join(ruleBooksDirectory.path, '$safe.json'));
  }

  /// Ensures starter Rule Books exist on disk and loads all saved JSON profiles.
  static List<EditingRuleBook> ensureInitialized() {
    if (_initialized && _cache.isNotEmpty) return List.unmodifiable(_cache);
    _initialized = true;
    _reloadFromDisk();
    if (_cache.isEmpty) {
      for (final starter in _builtInStarterRuleBooks()) {
        saveRuleBook(starter);
      }
      _activeProfileId = _cache.first.id;
      _persistActiveId();
    } else {
      _loadActiveId();
      final exists = _cache.any((b) => b.id == _activeProfileId);
      if (!exists) {
        _activeProfileId = _cache.first.id;
        _persistActiveId();
      }
    }
    return List.unmodifiable(_cache);
  }

  static void _reloadFromDisk() {
    final list = <EditingRuleBook>[];
    try {
      final dir = ruleBooksDirectory;
      for (final ent in dir.listSync()) {
        if (ent is! File) continue;
        final name = p.basename(ent.path);
        if (!name.endsWith('.json') || name.startsWith('_')) continue;
        try {
          final raw = ent.readAsStringSync(encoding: utf8);
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            list.add(
              EditingRuleBook.fromJson(Map<String, dynamic>.from(decoded)),
            );
          }
        } catch (_) {}
      }
    } catch (_) {}
    list.sort((a, b) => a.profileName.toLowerCase().compareTo(b.profileName.toLowerCase()));
    _cache = list;
  }

  static void _loadActiveId() {
    try {
      if (_activeMetaFile.existsSync()) {
        final decoded =
            jsonDecode(_activeMetaFile.readAsStringSync(encoding: utf8));
        if (decoded is Map && decoded['activeProfileId'] is String) {
          final id = (decoded['activeProfileId'] as String).trim();
          if (id.isNotEmpty) _activeProfileId = id;
        }
      }
    } catch (_) {}
  }

  static void _persistActiveId() {
    try {
      _activeMetaFile.writeAsStringSync(
        const JsonEncoder.withIndent('  ')
            .convert({'activeProfileId': _activeProfileId}),
        encoding: utf8,
      );
    } catch (_) {}
  }

  static List<EditingRuleBook> listRuleBooks() {
    ensureInitialized();
    return List.unmodifiable(_cache);
  }

  static EditingRuleBook getActiveRuleBook() {
    ensureInitialized();
    return _cache.firstWhere(
      (b) => b.id == _activeProfileId,
      orElse: () => _cache.first,
    );
  }

  static EditingRuleBook setActiveRuleBook(String id) {
    ensureInitialized();
    final match = _cache.firstWhere(
      (b) => b.id == id,
      orElse: () => _cache.first,
    );
    _activeProfileId = match.id;
    _persistActiveId();
    return match;
  }

  /// Creates or updates a Rule Book JSON file on disk and refreshes memory cache.
  static EditingRuleBook saveRuleBook(EditingRuleBook book) {
    final cleanId = book.id.trim().isEmpty
        ? EditingRuleBook.slugifyProfileId(book.profileName)
        : EditingRuleBook.slugifyProfileId(book.id);
    final stamped = book.copyWith(
      id: cleanId,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    _bookFile(cleanId).writeAsStringSync(stamped.toPrettyJson(), encoding: utf8);
    _reloadFromDisk();
    return stamped;
  }

  static EditingRuleBook createNewRuleBook({
    required String profileName,
    String description = '',
    EditingRuleBook? template,
  }) {
    ensureInitialized();
    final baseId = EditingRuleBook.slugifyProfileId(profileName);
    var uniqueId = baseId;
    int suffix = 2;
    while (_cache.any((b) => b.id == uniqueId)) {
      uniqueId = '${baseId}_$suffix';
      suffix++;
    }
    final base = template ?? getActiveRuleBook();
    final created = base.copyWith(
      id: uniqueId,
      profileName: profileName.trim().isEmpty ? 'New Channel' : profileName.trim(),
      description: description,
      updatedAtIso: DateTime.now().toIso8601String(),
    );
    final saved = saveRuleBook(created);
    setActiveRuleBook(saved.id);
    return saved;
  }

  static bool deleteRuleBook(String id) {
    ensureInitialized();
    if (_cache.length <= 1) return false; // Always keep at least one active Rule Book
    try {
      final f = _bookFile(id);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
    _reloadFromDisk();
    if (!_cache.any((b) => b.id == _activeProfileId) && _cache.isNotEmpty) {
      _activeProfileId = _cache.first.id;
      _persistActiveId();
    }
    return true;
  }

  static EditingRuleBook importFromJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw Exception('Rule Book JSON must be an object.');
    }
    final parsed = EditingRuleBook.fromJson(Map<String, dynamic>.from(decoded));
    final saved = saveRuleBook(parsed);
    setActiveRuleBook(saved.id);
    return saved;
  }

  static List<EditingRuleBook> _builtInStarterRuleBooks() => [
        EditingRuleBook(
          id: 'default_channel',
          profileName: 'Default Channel (Talking Head)',
          description:
              'Clean YouTube & educational talking-head profile with smooth breath-safe cuts.',
          preferredSkillId: 'auto',
          audioRules: const AudioRuleBookConfig(
            voiceDb: -14.0,
            musicDb: -26.0,
            maxNoiseReductionLevel: 0.35,
          ),
          multiCamRules: const MultiCamRuleBookConfig(
            hostRatio: 0.65,
            guestRatio: 0.20,
            wideShotRatio: 0.15,
          ),
          pacingRules: const PacingRuleBookConfig(
            targetCutCadenceSec: 4.5,
            maxPauseSec: 0.75,
            jumpCutDeadAir: true,
            preserveNaturalBreaths: true,
            brollIntervalSec: 8.0,
            energyProfile: 'conversational',
          ),
          captionStyle: const CaptionRuleBookConfig(
            preset: 'urdu_nastaleeq',
            fontName: 'Noto Nastaliq Urdu',
            fontSize: 52,
            yPosition: 0.80,
            wordsPerLine: 4,
            highlightColorHex: '#FACC15',
            isRtl: true,
          ),
          customRules: const [
            CustomEditingRule(
              rule: 'Never cut in the middle of a [BREATH] or active word; snap cuts to [PAUSE] or [SILENCE] midpoints.',
              reason: 'Prevents jarring robotic jump cuts and keeps vocal delivery natural.',
            ),
            CustomEditingRule(
              rule: 'Keep background music at least 12 dB quieter than spoken voice and enable Auto-Ducking.',
              reason: 'Protects speech intelligibility on phone speakers without fatiguing viewers.',
            ),
            CustomEditingRule(
              rule: 'Cap noise reduction at 35% maximum strength.',
              reason: 'Over-aggressive denoising strips vocal warmth and introduces metallic underwater artifacts.',
            ),
          ],
          updatedAtIso: DateTime.now().toIso8601String(),
        ),
        EditingRuleBook(
          id: 'emotional_story_reel',
          profileName: 'Emotional Reel & Islamic Story',
          description:
              'Slow cinematic pacing that honors dramatic pauses, spiritual reflection, and vocal resonance.',
          preferredSkillId: 'EmotionalReelSkill',
          audioRules: const AudioRuleBookConfig(
            voiceDb: -14.0,
            musicDb: -24.0,
            maxNoiseReductionLevel: 0.25,
          ),
          multiCamRules: const MultiCamRuleBookConfig(
            hostRatio: 0.80,
            guestRatio: 0.05,
            wideShotRatio: 0.15,
          ),
          pacingRules: const PacingRuleBookConfig(
            targetCutCadenceSec: 6.5,
            maxPauseSec: 1.80,
            jumpCutDeadAir: false,
            preserveNaturalBreaths: true,
            brollIntervalSec: 6.0,
            energyProfile: 'cinematic',
          ),
          captionStyle: const CaptionRuleBookConfig(
            preset: 'cinematic_dual',
            fontName: 'Noto Nastaliq Urdu',
            fontSize: 54,
            yPosition: 0.78,
            wordsPerLine: 4,
            highlightColorHex: '#F59E0B',
            isRtl: true,
          ),
          customRules: const [
            CustomEditingRule(
              rule: 'Preserve dramatic [PAUSE] cues up to 1.8s and never strip [BREATH] before key emotional lines.',
              reason: 'Emotional storytelling needs breathing room so the audience feels the weight of the message.',
            ),
            CustomEditingRule(
              rule: 'Use smooth ambient pads or vocal-only nasheed hum instead of percussive music.',
              reason: 'Matches Islamic & reflective channel identity while maintaining serene immersion.',
            ),
          ],
          updatedAtIso: DateTime.now().toIso8601String(),
        ),
        EditingRuleBook(
          id: 'podcast_multicam_pro',
          profileName: 'Podcast Multi-Cam Studio',
          description:
              '2-4 camera interview/podcast profile balancing host, guest reaction shots, and wide establishing frames.',
          preferredSkillId: 'PodcastMultiCamSkill',
          audioRules: const AudioRuleBookConfig(
            voiceDb: -14.0,
            musicDb: -30.0,
            maxNoiseReductionLevel: 0.30,
          ),
          multiCamRules: const MultiCamRuleBookConfig(
            hostRatio: 0.45,
            guestRatio: 0.40,
            wideShotRatio: 0.15,
          ),
          pacingRules: const PacingRuleBookConfig(
            targetCutCadenceSec: 5.5,
            maxPauseSec: 1.10,
            jumpCutDeadAir: true,
            preserveNaturalBreaths: true,
            brollIntervalSec: 0.0,
            energyProfile: 'conversational',
          ),
          captionStyle: const CaptionRuleBookConfig(
            preset: 'podcast_pill',
            fontName: 'Montserrat Bold',
            fontSize: 48,
            yPosition: 0.82,
            wordsPerLine: 5,
            highlightColorHex: '#22D3EE',
            isRtl: false,
          ),
          customRules: const [
            CustomEditingRule(
              rule: 'Hold camera switches for at least 2.5 seconds and cut on [LAUGHTER] or speaker turn-taking pauses.',
              reason: 'Avoids dizzying rapid camera ping-pong while capturing genuine guest reactions.',
            ),
            CustomEditingRule(
              rule: 'Return to Wide Shot for ~15% of runtime during overlapping laughter or topic transitions.',
              reason: 'Re-establishes spatial context and gives the conversation a broadcast studio feel.',
            ),
          ],
          updatedAtIso: DateTime.now().toIso8601String(),
        ),
        EditingRuleBook(
          id: 'viral_text_story',
          profileName: 'Viral Shorts & Text Story',
          description:
              'High-retention 9:16 short-form profile with tight hooks, bold captions, and zero dead air.',
          preferredSkillId: 'TextStorySkill',
          audioRules: const AudioRuleBookConfig(
            voiceDb: -13.0,
            musicDb: -22.0,
            maxNoiseReductionLevel: 0.45,
          ),
          multiCamRules: const MultiCamRuleBookConfig(
            hostRatio: 0.70,
            guestRatio: 0.15,
            wideShotRatio: 0.15,
          ),
          pacingRules: const PacingRuleBookConfig(
            targetCutCadenceSec: 2.5,
            maxPauseSec: 0.40,
            jumpCutDeadAir: true,
            preserveNaturalBreaths: false,
            brollIntervalSec: 3.5,
            energyProfile: 'punchy',
          ),
          captionStyle: const CaptionRuleBookConfig(
            preset: 'hormozi',
            fontName: 'Impact',
            fontSize: 60,
            yPosition: 0.72,
            wordsPerLine: 3,
            highlightColorHex: '#FACC15',
            isRtl: false,
          ),
          customRules: const [
            CustomEditingRule(
              rule: 'Trim every [SILENCE] and pause longer than 0.40s while leaving a 40ms safety pad before speech.',
              reason: 'Short-form viewers swipe away within 1 second of dead air; 40ms padding prevents clipped consonants.',
            ),
            CustomEditingRule(
              rule: 'Deliver a visual pattern interrupt (B-roll, text pop, or punch-zoom) every 2.5 to 3.5 seconds.',
              reason: 'Maintains high average percentage viewed on Reels, TikTok, and YouTube Shorts.',
            ),
          ],
          updatedAtIso: DateTime.now().toIso8601String(),
        ),
      ];
}
