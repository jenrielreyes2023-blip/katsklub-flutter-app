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
class AiChatService {
  static const String _endpoint =
      'https://api.apisfreellm.com/v1/chat/completions';
  static const Duration _minInterval = Duration(milliseconds: 1100);
  static const Duration _requestTimeout = Duration(seconds: 30);

  static DateTime? _lastRequestTime;

  /// Sends a chat message to the persona LLM endpoint and returns the persona's reply.
  ///
  /// - [personaName]: Display name of the persona (e.g. 'Yume', 'Aiko').
  /// - [personaStyle]: Personality brief (e.g. 'bubbly, anime enthusiast, cozy').
  /// - [history]: Previous conversation turns; only the last 10 are sent.
  /// - [userMessage]: New incoming message from the user.
  /// - [maxTokens]: Maximum tokens for the response (default: 400).
  ///
  /// Throttles calls to ensure at least 1.1s between requests (1 req/sec API limit).
  /// Returns a friendly Tagalog fallback on any error, timeout, or non-200 status code.
  Future<String> sendMessage({
    required String personaName,
    required String personaStyle,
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
              'You are $personaName, a friendly AI chat friend inside the Katsklub app. '
              'Personality: $personaStyle. Reply in casual Taglish, short 1-3 sentences, '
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
// Example Usage in a KatsKlub Chat Screen:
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
//     setState(() {
//       _isTyping = true;
//     });
//
//     // Call AiChatService with persona personality and recent conversation history
//     final reply = await _aiChatService.sendMessage(
//       personaName: 'Yume',
//       personaStyle: 'bubbly, anime lover, gamer girl',
//       history: _history,
//       userMessage: userText,
//     );
//
//     setState(() {
//       // Append both user message and assistant reply to the history
//       _history.add(AiChatMessage(role: 'user', content: userText));
//       _history.add(AiChatMessage(role: 'assistant', content: reply));
//       _isTyping = false;
//     });
//   }
// }
// ```
