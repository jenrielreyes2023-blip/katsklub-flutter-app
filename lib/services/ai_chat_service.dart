import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;

/// Represents a single message in the AI chat conversation.
class AiChatMessage {
  final String role;
  final String content;

  const AiChatMessage({
    required this.role,
    required this.content,
  });

  Map<String, dynamic> toJson() {
    return {
      'role': role,
      'content': content,
    };
  }

  factory AiChatMessage.fromJson(Map<String, dynamic> json) {
    return AiChatMessage(
      role: json['role']?.toString() ?? '',
      content: json['content']?.toString() ?? '',
    );
  }
}

/// Service providing AI Chat Friend responses via the free LLM completion endpoint.
/// The AI chat friend is Dino, triggered by mentioning @Dino in chat.
class AiChatService {
  static const String _endpoint =
      'https://api.apisfreellm.com/v1/chat/completions';
  static const Duration _minInterval = Duration(milliseconds: 1100);
  static const Duration _requestTimeout = Duration(seconds: 30);

  /// Default persona name for the AI chat friend.
  static const String defaultPersonaName = 'Dino';

  /// The mention trigger used to invoke the AI chat friend in chat.
  static const String mentionTrigger = '@Dino';

  static DateTime? _lastRequestTime;

  /// Returns true if [text] mentions Dino via the `@Dino` trigger.
  static bool hasMention(String text) {
    return text.contains(RegExp(r'@Dino\b', caseSensitive: false));
  }

  /// Strips the `@Dino` mention trigger from the incoming message text.
  static String stripMention(String text) {
    return text.replaceAll(RegExp(r'@Dino\b', caseSensitive: false), '').trim();
  }

  /// Sends a chat message to the Dino AI chat friend endpoint and returns Dino's reply.
  ///
  /// - [personaName]: Display name of the persona (defaults to 'Dino').
  /// - [personaStyle]: Personality brief (defaults to 'friendly, witty, and fun').
  /// - [history]: Previous conversation turns; only the last 10 are sent.
  /// - [userMessage]: Incoming message from the user (containing @Dino trigger or query).
  /// - [maxTokens]: Maximum tokens for the response (default: 400).
  ///
  /// Throttles calls to ensure at least 1.1s between requests (1 req/sec API limit).
  /// Returns a friendly Tagalog fallback on any error, timeout, or non-200 status code.
  Future<String> sendMessage({
    String personaName = defaultPersonaName,
    String personaStyle = 'friendly, witty, and fun',
    required List<AiChatMessage> history,
    required String userMessage,
    int maxTokens = 400,
  }) async {
    final fallbackReply =
        'Busy pa si $personaName ngayon, try mo ulit in a bit ha?';

    try {
      // Throttle: wait at least 1.1 seconds between calls (API limit is 1 req/sec)
      if (_lastRequestTime != null) {
        final elapsed = DateTime.now().difference(_lastRequestTime!);
        if (elapsed < _minInterval) {
          await Future.delayed(_minInterval - elapsed);
        }
      }
      _lastRequestTime = DateTime.now();

      // Send only the last 10 messages from history to stay under the limit
      final recentHistory = history.length > 10
          ? history.sublist(history.length - 10)
          : history;

      final messages = <Map<String, dynamic>>[
        {
          'role': 'system',
          'content':
              'You are Dino, a friendly AI chat friend inside the Katsklub app. '
              'Personality: $personaStyle. Everywhere you reply, you must introduce and '
              'present yourself as Dino. Reply in casual Taglish, short 1-3 sentences, '
              'warm and fun. Never say you are an AI model. Never ask for passwords, '
              'money, or personal info.',
        },
        ...recentHistory.map((m) => m.toJson()),
        {
          'role': 'user',
          'content': userMessage,
        },
      ];

      final response = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': 'free-ai',
              'messages': messages,
              'temperature': 0.8,
              'max_tokens': maxTokens,
            }),
          )
          .timeout(_requestTimeout);

      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final choices = decoded['choices'];
          if (choices is List && choices.isNotEmpty) {
            final firstChoice = choices[0];
            if (firstChoice is Map<String, dynamic>) {
              final message = firstChoice['message'];
              if (message is Map<String, dynamic>) {
                final content = message['content'];
                if (content is String && content.trim().isNotEmpty) {
                  return content.trim();
                }
              }
            }
          }
        }
      }

      return fallbackReply;
    } catch (_) {
      return fallbackReply;
    }
  }
}

// ============================================================================
// Example Usage in a KatsKlub Chat Screen (@Dino Trigger):
// ============================================================================
//
// ```dart
// class _ChatScreenState extends State<ChatScreen> {
//   final AiChatService _aiChatService = AiChatService();
//   final List<AiChatMessage> _history = [];
//   bool _isTyping = false;
//
//   Future<void> _handleSendMessage(String userText) async {
//     if (userText.trim().isEmpty) return;
//
//     // 1. Add user's message to UI history
//     setState(() {
//       _history.add(AiChatMessage(role: 'user', content: userText));
//     });
//
//     // 2. Trigger Dino if the user types @Dino in chat
//     if (AiChatService.hasMention(userText)) {
//       setState(() {
//         _isTyping = true;
//       });
//
//       // 3. Dino replies as himself
//       final reply = await _aiChatService.sendMessage(
//         personaName: AiChatService.defaultPersonaName,
//         personaStyle: 'friendly, witty, and fun',
//         history: _history,
//         userMessage: userText,
//       );
//
//       setState(() {
//         _history.add(AiChatMessage(role: 'assistant', content: reply));
//         _isTyping = false;
//       });
//     }
//   }
// }
// ```
