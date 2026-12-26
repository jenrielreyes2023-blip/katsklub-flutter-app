import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/user.dart';
import '../screens/uno_lobby_screen.dart';
import '../utils/update_checker.dart';
import 'feed_service.dart';

/// Global listener for incoming real-time UNO friend invites.
/// Shows an Accept / Decline popup anywhere inside KatsKlub via [UpdateChecker.navigatorKey].
class UnoInviteService {
  UnoInviteService._();
  static final UnoInviteService instance = UnoInviteService._();

  User? _currentUser;
  bool _dialogShowing = false;

  void initSocketListeners(User user) {
    _currentUser = user;
    final socket = FeedService.getSocket();
    if (socket == null) return;
    socket.off('uno:invite_received', _onInviteReceived);
    socket.on('uno:invite_received', _onInviteReceived);
  }

  void _onInviteReceived(dynamic raw) {
    if (_dialogShowing || _currentUser == null || raw is! Map) return;
    final ctx = UpdateChecker.navigatorKey.currentContext;
    if (ctx == null) return;

    final data = Map<String, dynamic>.from(raw);
    final tableId = data['tableId']?.toString() ?? '';
    if (tableId.isEmpty) return;

    final title = data['title']?.toString() ?? 'Kats UNO';
    final mode = data['mode']?.toString() ?? '1v1';
    final stake = (data['stake'] as num?)?.toInt() ?? 0;
    final preferredSeat = (data['preferredSeat'] as num?)?.toInt();
    final inviter = data['inviter'] is Map
        ? Map<String, dynamic>.from(data['inviter'] as Map)
        : const <String, dynamic>{};
    final inviterName = inviter['fullName']?.toString() ?? 'A friend';
    final inviterAvatar = inviter['avatarUrl']?.toString() ?? '';

    _dialogShowing = true;
    HapticFeedback.mediumImpact();

    showDialog<void>(
      context: ctx,
      barrierDismissible: true,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF4B1D5C), Color(0xFF1A0E2E)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: const Color(0xFFF5B237).withValues(alpha: 0.78),
              width: 1.8,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.55),
                blurRadius: 20,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFFF5B237).withValues(alpha: 0.55),
                  ),
                ),
                child: Text(
                  'UNO ${mode == '4p' ? '4-PLAYER' : '1v1'} INVITE',
                  style: const TextStyle(
                    color: Color(0xFFFDE68A),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.9,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFF5B237), width: 2.2),
                ),
                clipBehavior: Clip.antiAlias,
                child: inviterAvatar.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: inviterAvatar,
                        fit: BoxFit.cover,
                        errorWidget: (_, __, ___) => const Icon(
                          Icons.person_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      )
                    : const Icon(
                        Icons.person_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
              ),
              const SizedBox(height: 12),
              Text(
                '$inviterName invited you!',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '$title • ${stake > 0 ? "🪙 $stake Coins" : "Free Play"}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFDE68A),
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        FeedService.getSocket()?.emit('uno:respond_invite', {
                          'tableId': tableId,
                          'accept': false,
                        });
                        Navigator.of(dialogCtx).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.25),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Decline',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(dialogCtx).pop();
                        final nav = UpdateChecker.navigatorKey.currentState;
                        if (nav != null && _currentUser != null) {
                          nav.push(
                            MaterialPageRoute(
                              builder: (_) => UnoLobbyScreen(
                                user: _currentUser!,
                                acceptInviteTableId: tableId,
                                acceptInvitePreferredSeat: preferredSeat,
                              ),
                            ),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFF5B237),
                        foregroundColor: const Color(0xFF2D1B02),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Accept & Join',
                        style: TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      _dialogShowing = false;
    });
  }
}
