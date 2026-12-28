import '../models/editor_models.dart';

class RetentionHighlight {
  final double startSec;
  final double endSec;
  final String text;
  final int score;
  final String keywords;

  const RetentionHighlight({
    required this.startSec,
    required this.endSec,
    required this.text,
    required this.score,
    required this.keywords,
  });
}

class RetentionEditorService {
  RetentionEditorService._();

  static const Set<String> _stopWords = {
    'about', 'after', 'again', 'also', 'among', 'and', 'are', 'because',
    'been', 'before', 'being', 'between', 'but', 'can', 'could', 'did',
    'does', 'during', 'each', 'for', 'from', 'had', 'has', 'have', 'her',
    'here', 'him', 'his', 'how', 'into', 'its', 'just', 'like', 'more',
    'most', 'much', 'must', 'near', 'not', 'our', 'out', 'over', 'own',
    'same', 'she', 'should', 'some', 'such', 'than', 'that', 'the', 'their',
    'them', 'then', 'there', 'these', 'they', 'this', 'those', 'through',
    'under', 'very', 'was', 'were', 'what', 'when', 'where', 'which', 'who',
    'will', 'with', 'would', 'your',
  };

  static const Set<String> _impactWords = {
    'amazing', 'attack', 'breakthrough', 'critical', 'danger', 'destroy',
    'discovered', 'emergency', 'explosion', 'first', 'hidden', 'incredible',
    'never', 'secret', 'surprising', 'survived', 'unbelievable', 'warning',
    'world', 'worst', 'impossible', 'shocking', 'powerful', 'massive',
  };

  static List<RetentionHighlight> analyze(
    List<CaptionItem> captions, {
    int maxHighlights = 12,
  }) {
    final candidates = <RetentionHighlight>[];
    for (final caption in captions) {
      final text = caption.text.trim();
      if (text.isEmpty) continue;
      final words = RegExp(r"[A-Za-z0-9'-]+")
          .allMatches(text)
          .map((match) => match.group(0)!)
          .toList();
      if (words.isEmpty) continue;
      final lowerWords = words.map((word) => word.toLowerCase()).toList();
      final hasNumber = lowerWords.any((word) => RegExp(r'\d').hasMatch(word));
      final impactCount =
          lowerWords.where(_impactWords.contains).toSet().length;
      final isQuestion = text.contains('?');
      final strongNouns = lowerWords
          .where((word) =>
              word.length >= 6 &&
              !_stopWords.contains(word) &&
              !RegExp(r'^\d+$').hasMatch(word))
          .toSet()
          .take(3)
          .toList();
      final score = ((hasNumber ? 2 : 0) +
          impactCount * 2 +
          (isQuestion ? 1 : 0) +
          strongNouns.length.clamp(0, 2))
          .toInt();
      if (score < 2) continue;

      final start = caption.startSec.clamp(0.0, 999999.0).toDouble();
      final end = caption.endSec.clamp(start + 0.15, 999999.0).toDouble();
      candidates.add(RetentionHighlight(
        startSec: start,
        endSec: end,
        text: text,
        score: score,
        keywords: strongNouns.isEmpty ? text : strongNouns.join(' '),
      ));
    }

    candidates.sort((a, b) {
      final scoreOrder = b.score.compareTo(a.score);
      return scoreOrder != 0 ? scoreOrder : a.startSec.compareTo(b.startSec);
    });
    final selected = <RetentionHighlight>[];
    for (final candidate in candidates) {
      final overlaps = selected.any((item) =>
          candidate.startSec < item.endSec &&
          item.startSec < candidate.endSec);
      if (overlaps) continue;
      selected.add(candidate);
      if (selected.length >= maxHighlights) break;
    }
    selected.sort((a, b) => a.startSec.compareTo(b.startSec));
    return selected;
  }
}
