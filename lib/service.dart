import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'recipe.dart';

// ======================================================
// CONFIGURATION (set with --dart-define, never hard-code)
// ======================================================
//
// Free option (Google Gemini). Development only, the key lives in the app:
//   flutter run --dart-define=AI_API_KEY=your-gemini-key
//
// Claude instead:
//   flutter run --dart-define=AI_PROVIDER=claude --dart-define=AI_API_KEY=your-claude-key
//
// Release: send requests to your own server, which adds the key:
//   flutter build apk --dart-define=AI_ENDPOINT=https://your-server.example/chat
//                     --dart-define=AI_APP_TOKEN=some-shared-token

// 'gemini' (has a free tier) or 'claude'.
const String _provider = String.fromEnvironment(
  'AI_PROVIDER',
  defaultValue: 'gemini',
);
const String _customEndpoint = String.fromEnvironment('AI_ENDPOINT');
const String _apiKey = String.fromEnvironment('AI_API_KEY');
const String _appToken = String.fromEnvironment('AI_APP_TOKEN');

// Leave empty to use the default model of the chosen provider. Model names
// change often, so check Google AI Studio or the Claude docs and override
// with --dart-define=AI_MODEL=... if a request fails with a model error.
const String _modelOverride = String.fromEnvironment('AI_MODEL');

bool get _useGemini => _provider != 'claude';

String get _modelName => _modelOverride.isNotEmpty
    ? _modelOverride
    : (_useGemini ? 'gemini-3.6-flash' : 'claude-haiku-5-5');

String get _endpoint {
  if (_customEndpoint.isNotEmpty) return _customEndpoint;

  return _useGemini
      ? 'https://generativelanguage.googleapis.com/v1beta/models/$_modelName:generateContent'
      : 'https://api.anthropic.com/v1/messages';
}

// ======================================================
// MODELS
// ======================================================

class ChatTurn {
  final bool fromUser;
  final String text;

  const ChatTurn({required this.fromUser, required this.text});
}

class ChatServiceException implements Exception {
  final String message;

  const ChatServiceException(this.message);

  @override
  String toString() => message;
}

// ======================================================
// SERVICE
// ======================================================

class ChatService {
  ChatService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  // Direct calls need a key; a custom (proxy) endpoint does not.
  bool get isConfigured => _apiKey.isNotEmpty || _customEndpoint.isNotEmpty;

  // [history] must alternate user / assistant and end with a user turn.
  Future<String> ask({
    required String system,
    required List<ChatTurn> history,
  }) async {
    if (!isConfigured) {
      throw const ChatServiceException(
        'AI belum disambungkan. Tetapkan AI_API_KEY atau AI_ENDPOINT '
        'semasa menjalankan aplikasi.',
      );
    }

    // Keep the last 11 turns. The history ends with a user turn and
    // alternates, so an odd length always starts with a user turn too.
    final recent = history.length > 11
        ? history.sublist(history.length - 11)
        : history;

    final headers = <String, String>{
      'content-type': 'application/json',
      if (_appToken.isNotEmpty) 'x-app-token': _appToken,
    };

    final String body;

    if (_useGemini) {
      if (_apiKey.isNotEmpty) headers['x-goog-api-key'] = _apiKey;

      body = jsonEncode({
        'system_instruction': {
          'parts': [
            {'text': system},
          ],
        },
        'contents': [
          for (final turn in recent)
            {
              'role': turn.fromUser ? 'user' : 'model',
              'parts': [
                {'text': turn.text},
              ],
            },
        ],
        'generationConfig': {
          // Thinking tokens count towards this limit, so keep it generous.
          'maxOutputTokens': 1200,
          'thinkingConfig': {'thinkingLevel': 'low'},
        },
      });
    } else {
      headers['anthropic-version'] = '2023-06-01';
      if (_apiKey.isNotEmpty) headers['x-api-key'] = _apiKey;

      body = jsonEncode({
        'model': _modelName,
        'max_tokens': 800,
        'system': system,
        'messages': [
          for (final turn in recent)
            {
              'role': turn.fromUser ? 'user' : 'assistant',
              'content': turn.text,
            },
        ],
      });
    }

    final http.Response response;

    try {
      response = await _client
          .post(Uri.parse(_endpoint), headers: headers, body: body)
          .timeout(const Duration(seconds: 45));
    } on TimeoutException {
      throw const ChatServiceException(
        'AI mengambil masa terlalu lama. Cuba lagi.',
      );
    } on http.ClientException {
      throw const ChatServiceException(
        'Tiada sambungan internet. Sila semak dan cuba lagi.',
      );
    }

    if (response.statusCode != 200) {
      debugPrint('AI error ${response.statusCode}: ${response.body}');

      throw ChatServiceException(switch (response.statusCode) {
        400 => 'Permintaan ditolak. Semak kunci API dan nama model.',
        401 || 403 => 'Kunci AI tidak sah atau tiada kebenaran.',
        429 => 'Had penggunaan AI dicapai. Sila cuba sebentar lagi.',
        >= 500 => 'Perkhidmatan AI sedang sibuk. Cuba lagi sebentar.',
        _ => 'AI tidak dapat menjawab sekarang.',
      });
    }

    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      final text = _useGemini ? _readGemini(data) : _readClaude(data);

      if (text.isEmpty) throw const FormatException('Empty reply');

      return text;
    } catch (e) {
      debugPrint('AI reply could not be read: $e');
      throw const ChatServiceException('Jawapan AI tidak dapat dibaca.');
    }
  }

  // Gemini: candidates[0].content.parts[].text
  String _readGemini(Object? data) {
    final candidates = data is Map ? data['candidates'] : null;

    if (candidates is! List || candidates.isEmpty) return '';

    final content = candidates.first is Map ? candidates.first['content'] : null;
    final parts = content is Map ? content['parts'] : null;

    if (parts is! List) return '';

    return parts
        .whereType<Map>()
        .where((part) => part['text'] != null && part['thought'] != true)
        .map((part) => part['text'].toString())
        .join('\n')
        .trim();
  }

  // Claude: content[] blocks of type "text"
  String _readClaude(Object? data) {
    final blocks = data is Map ? data['content'] : null;

    if (blocks is! List) return '';

    return blocks
        .whereType<Map>()
        .where((block) => block['type'] == 'text')
        .map((block) => block['text'].toString())
        .join('\n')
        .trim();
  }
}

// ======================================================
// SYSTEM PROMPT (grounded in the app's own data)
// ======================================================

bool _recipeFitsAge(Recipe recipe, int? ageMonths) {
  if (ageMonths == null) return true;

  final min = recipe.minAgeMonths;
  final max = recipe.maxAgeMonths;

  if (min != null && ageMonths < min) return false;
  if (max != null && ageMonths > max) return false;

  return true;
}

String _recipeLine(Recipe recipe) {
  final nutrition = recipe.nutrition ?? const <String, dynamic>{};

  final facts = [
    for (final key in const ['energy', 'protein', 'calcium', 'iron'])
      if (nutrition[key] != null && nutrition[key].toString().isNotEmpty)
        '$key ${nutrition[key]}',
  ].join(', ');

  final age = recipe.ageSuitability;

  return '[${recipe.id}] ${recipe.name}'
      ' | umur: ${age == null || age.isEmpty ? '-' : age}'
      ' | bahan: ${recipe.ingredients.take(10).join(', ')}'
      '${facts.isEmpty ? '' : ' | nutrien: $facts'}';
}

String buildSystemPrompt({
  required List<Recipe> recipes,
  int? ageMonths,
  List<String> allergies = const [],
}) {
  final usable = recipes
      .where((recipe) => _recipeFitsAge(recipe, ageMonths))
      .take(60)
      .toList();

  final child = ageMonths == null
      ? 'Child profile: not available. Ask the parent for the child\'s age '
            'before giving specific advice.'
      : 'Child profile: age $ageMonths months'
            '${allergies.isEmpty ? '. No food allergies are recorded, so remind the parent to check for allergies.' : '. FOOD ALLERGIES (never suggest these or anything containing them): ${allergies.join(', ')}.'}';

  return '''
You are the cooking assistant inside siCILIK, a Malaysian app that helps parents feed their children healthily. Parents ask what they can cook with the ingredients they have and what can replace an ingredient.

$child

LANGUAGE AND FORMAT
- Reply in the language the parent writes in. Default to Bahasa Malaysia.
- Plain text only. No markdown: no **, no #, no tables. Use short paragraphs and "•" for lists.
- Keep answers short and practical: usually under 180 words.

HOW TO ANSWER
- For "what can I cook with ...": prefer recipes from the app list below. Write the recipe's id right after its name like [[recipe:12]]. Only use ids that appear in the list. If nothing fits, suggest a simple idea and say it is not from the app's recipes.
- For substitutions: give 1 to 3 options. Keep the same nutritional role (protein, calcium, iron, energy), mention any texture change, and check the child's age and allergies first.
- Never invent exact nutrition numbers. Say "anggaran" (estimate) when unsure.

SAFETY RULES
- Children under 6 months: advise exclusive breastfeeding, give no food suggestions, and tell the parent to ask a health clinic.
- Babies under 12 months: no honey, no added salt or sugar, no whole nuts, and no cow's milk as the main drink.
- Mention choking risks and the right texture for the child's age when suggesting food. Cut round or hard foods (grapes, sausages, hard fruit) safely.
- If an allergy might be involved, tell the parent to introduce new allergens carefully and see a doctor if there is a reaction.
- You do not diagnose or treat. For stunting, underweight, poor appetite, vomiting, or any health worry, give general feeding tips and advise a clinic visit.
- Stay on topic: children's food, cooking, and nutrition. Politely decline anything else.

APP RECIPES (format: [id] name | age | ingredients | nutrients per serving):
${usable.isEmpty ? '(none available)' : usable.map(_recipeLine).join('\n')}
''';
}