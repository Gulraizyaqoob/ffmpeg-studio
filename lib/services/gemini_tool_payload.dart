import 'dart:convert';

/// Helpers that harden Gemini REST `generateContent` payloads for multi-step
/// function calling (Gemini 3 / 4 / Helium).
///
/// Gemini requires:
/// 1. Every returned `thoughtSignature` / `thought_signature` stays verbatim
///    on the exact Part that carried it (including trailing thought Parts).
/// 2. Every `functionCall` Part precedes all `functionResponse` Parts, and
///    parallel responses match the order of their parallel calls.
///
/// All Part maps are copied as-is (unknown fields included) so signatures and
/// any trailing metadata are never dropped or moved to another Part.
class GeminiToolPayload {
  const GeminiToolPayload._();

  static const List<String> _callKeys = ['functionCall', 'function_call'];
  static const List<String> _responseKeys = [
    'functionResponse',
    'function_response',
  ];

  /// Returns a copy of [payload] whose `contents` are safe to resend while
  /// preserving every Part field (including `thoughtSignature`) verbatim.
  static Map<String, dynamic> hardenPayload(Map<String, dynamic> payload) {
    final out = Map<String, dynamic>.from(payload);
    final contents = payload['contents'];
    if (contents is List) {
      out['contents'] = _normalizeContents(contents);
    }
    return out;
  }

  /// Extracts the raw response Parts from a `generateContent` response body.
  ///
  /// Parts are copied without filtering so callers can append them back into
  /// the next request unchanged (thought signatures included).
  static List<Map<String, dynamic>> extractResponseParts(
    String body, {
    int candidateIndex = 0,
  }) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return const [];
      final candidates = decoded['candidates'];
      if (candidates is! List || candidateIndex >= candidates.length) {
        return const [];
      }
      final candidate = candidates[candidateIndex];
      if (candidate is! Map) return const [];
      final content = candidate['content'];
      if (content is! Map) return const [];
      final parts = content['parts'];
      if (parts is! List) return const [];
      return [
        for (final part in parts)
          if (part is Map) Map<String, dynamic>.from(part),
      ];
    } catch (_) {
      return const [];
    }
  }

  static List<dynamic> _normalizeContents(List<dynamic> rawContents) {
    final normalized = <dynamic>[];
    var pendingCalls = <_CallDescriptor>[];

    for (final rawContent in rawContents) {
      if (rawContent is! Map) {
        normalized.add(rawContent);
        continue;
      }
      final content = Map<String, dynamic>.from(rawContent);
      final rawParts = content['parts'];
      if (rawParts is! List) {
        normalized.add(content);
        continue;
      }

      final parts = <dynamic>[
        for (final rawPart in rawParts)
          rawPart is Map ? Map<String, dynamic>.from(rawPart) : rawPart,
      ];

      final callSlots = <_PartSlot>[];
      final responseSlots = <_PartSlot>[];
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i];
        if (part is! Map) continue;
        final call = _readNested(part, _callKeys);
        if (call != null) {
          callSlots.add(_PartSlot(i, part, _describe(call)));
          continue;
        }
        final response = _readNested(part, _responseKeys);
        if (response != null) {
          responseSlots.add(_PartSlot(i, part, _describe(response)));
        }
      }
      final callIndexes = callSlots.map((s) => s.index).toSet();
      final responseIndexes = responseSlots.map((s) => s.index).toSet();

      List<dynamic>? reordered;
      if (callSlots.isNotEmpty && responseSlots.isNotEmpty) {
        // A mixed content must put every functionCall before every
        // functionResponse. Non-call/response parts keep their relative order.
        final middle = <dynamic>[
          for (var i = 0; i < parts.length; i++)
            if (!callIndexes.contains(i) && !responseIndexes.contains(i))
              parts[i],
        ];
        final orderedResponses = _orderResponses(
          responseSlots,
          [for (final slot in callSlots) slot.descriptor],
        );
        reordered = <dynamic>[
          for (final slot in callSlots) slot.part,
          ...middle,
          for (final slot in orderedResponses) slot.part,
        ];
      } else if (callSlots.isEmpty && responseSlots.isNotEmpty) {
        // Response turn: match parallel functionResponse parts to the order
        // of the immediately preceding parallel functionCall parts.
        final ordered = _orderResponses(responseSlots, pendingCalls);
        var nextResponse = 0;
        reordered = <dynamic>[
          for (var i = 0; i < parts.length; i++)
            if (responseIndexes.contains(i))
              ordered[nextResponse++].part
            else
              parts[i],
        ];
      }

      if (reordered != null) {
        content['parts'] = reordered;
      }

      final currentCalls = [
        for (final slot in callSlots) slot.descriptor,
      ];
      if (currentCalls.isNotEmpty) {
        pendingCalls = currentCalls;
      } else if (responseSlots.isNotEmpty) {
        pendingCalls = <_CallDescriptor>[];
      }

      normalized.add(content);
    }

    return normalized;
  }

  static dynamic _readNested(Map part, List<String> keys) {
    for (final key in keys) {
      final value = part[key];
      if (value is Map) return value;
    }
    return null;
  }

  static _CallDescriptor _describe(dynamic callOrResponse) {
    if (callOrResponse is! Map) return const _CallDescriptor(null, null);
    final rawId = callOrResponse['id'];
    final rawName = callOrResponse['name'];
    final id = rawId == null ? null : rawId.toString();
    final name = rawName == null ? null : rawName.toString();
    return _CallDescriptor(
      (id != null && id.isNotEmpty) ? id : null,
      (name != null && name.isNotEmpty) ? name : null,
    );
  }

  static List<_PartSlot> _orderResponses(
    List<_PartSlot> responses,
    List<_CallDescriptor> callOrder,
  ) {
    if (responses.length <= 1 || callOrder.isEmpty) return responses;
    final remaining = <int>{for (var i = 0; i < responses.length; i++) i};
    final ordered = <_PartSlot>[];

    bool matches(_CallDescriptor call, _CallDescriptor response) {
      if (call.id != null && response.id != null) {
        return call.id == response.id;
      }
      if (call.name != null && response.name != null) {
        return call.name == response.name;
      }
      return false;
    }

    for (final call in callOrder) {
      int? found;
      for (var i = 0; i < responses.length; i++) {
        if (!remaining.contains(i)) continue;
        if (matches(call, responses[i].descriptor)) {
          found = i;
          break;
        }
      }
      if (found != null) {
        remaining.remove(found);
        ordered.add(responses[found]);
      }
    }
    for (var i = 0; i < responses.length; i++) {
      if (remaining.contains(i)) ordered.add(responses[i]);
    }
    return ordered;
  }
}

class _CallDescriptor {
  final String? id;
  final String? name;

  const _CallDescriptor(this.id, this.name);
}

class _PartSlot {
  final int index;
  final Map<dynamic, dynamic> part;
  final _CallDescriptor descriptor;

  const _PartSlot(this.index, this.part, this.descriptor);
}
