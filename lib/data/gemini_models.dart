/// Shared Gemini model identifiers used for REST API requests.
///
/// Values omit the `models/` prefix; request URLs add it themselves
/// (for example `/v1beta/models/$model:generateContent`).
const String kGeminiFlashModel = 'gemini-3.8-flash';

/// Last-resort ordered fallbacks used only when both remote config and live
/// discovery fail (or when the catalog has no usable models).
const List<String> kGeminiEmergencyFallbackModels = [
  'gemini-helium',
  'gemini-4-hydrogen',
  kGeminiFlashModel,
  'gemini-3.5-flash-lite',
  'gemini-3.1-flash-lite',
  'gemini-2.5-flash-lite',
];
