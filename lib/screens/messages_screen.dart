import 'package:flutter/material.dart';

import '../models/post.dart';
import '../services/feed_service.dart';
import 'messages/chat_thread_screen.dart';
import 'messages/messages_inbox_screen.dart';

export 'messages/chat_thread_screen.dart';
export 'messages/message_bubble.dart' show LinkifiedText, SfDirectChatMessage;
export 'messages/messages_inbox_screen.dart';
export 'messages/voice_note_player.dart'
    show StandaloneVoiceTestScreen, VoiceNotePlayerForTest;

class MessagesScreen extends StatelessWidget {
  const MessagesScreen({
    this.initialThread,
    this.initialThreadId,
    this.initialGhostPost,
    this.isTabActive = true,
    this.onBack,
    super.key,
  });

  final MessageThread? initialThread;
  final int? initialThreadId;
  final Post? initialGhostPost;
  final bool isTabActive;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    if (initialThread != null || initialThreadId != null) {
      return ChatThreadScreen(
        initialThread: initialThread,
        initialThreadId: initialThreadId,
        initialGhostPost: initialGhostPost,
        onBack: onBack,
      );
    }

    return MessagesInboxScreen(
      isTabActive: isTabActive,
      onBack: onBack,
    );
  }
}
