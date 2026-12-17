import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

import '../../config/api_config.dart';
import '../../models/story.dart';
import '../../models/user.dart';
import '../../models/user_note.dart';
import '../../providers/theme_provider.dart';
import '../../services/auth_service.dart';
import '../../services/feed_service.dart';
import '../../widgets/remote_themed_icon.dart';
import '../story_viewer_screen.dart';

class MessagesNotesRail extends StatefulWidget {
  const MessagesNotesRail({
    super.key,
    required this.currentUser,
    required this.notes,
    required this.stories,
    required this.feedService,
    required this.onNotesChanged,
    required this.onReloadNotes,
    required this.onOpenThread,
  });

  final User? currentUser;
  final List<UserNote> notes;
  final List<Story> stories;
  final FeedService feedService;
  final ValueChanged<List<UserNote>> onNotesChanged;
  final VoidCallback onReloadNotes;
  final ValueChanged<MessageThread> onOpenThread;

  @override
  State<MessagesNotesRail> createState() => _MessagesNotesRailState();
}

class _MessagesNotesRailState extends State<MessagesNotesRail> {
  @override
  Widget build(BuildContext context) {
    return _buildNotesRail();
  }

  Widget _buildNotesRail() {
    if (widget.currentUser == null) return const SizedBox.shrink();

    UserNote? ownNote;
    for (final n in widget.notes) {
      if (n.userId == widget.currentUser!.id) {
        ownNote = n;
        break;
      }
    }

    final otherNotes = widget.notes.where((n) => n.userId != widget.currentUser!.id).toList();
    final showSnowCap = context.select<ThemeProvider, bool>(
      (p) => p.remoteTheme.ambientEffect == 'snow',
    );

    return Container(
      height: showSnowCap ? 128 : 124,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ListView.separated(
        key: const PageStorageKey<String>('messages_notes_rail'),
        primary: false,
        padding: EdgeInsets.fromLTRB(14, showSnowCap ? 6 : 0, 14, 0),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: 1 + otherNotes.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return _buildOwnNoteItem(ownNote, showSnowCap: showSnowCap);
          }
          final note = otherNotes[index - 1];
          return _buildOtherNoteItem(note, showSnowCap: showSnowCap);
        },
      ),
    );
  }

  void _openUserStories(String username) {
    if (username.isEmpty) return;
    final targetLower = username.trim().toLowerCase();
    final userStories = widget.stories.where((s) => s.authorUsername.trim().toLowerCase() == targetLower).toList();
    
    if (userStories.isNotEmpty) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StoryViewerScreen(
            storyGroups: [userStories],
            initialGroupIndex: 0,
            initialStoryIndex: 0,
          ),
        ),
      );
    }
  }

  Widget _buildOwnNoteItem(UserNote? ownNote, {bool showSnowCap = false}) {
    final hasNote = ownNote != null;
    final avatarUrl = widget.currentUser?.avatarUrl ?? '';
    final resolvedAvatar = ApiConfig.assetUrl(avatarUrl);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final ownStories = widget.stories.where((s) => s.ownedByMe).toList();
    final hasStories = ownStories.isNotEmpty;

    final bubbleBg = isDark ? const Color(0xFF262626) : Colors.white;
    final bubbleTextColor = isDark ? Colors.white : const Color(0xFF111827);
    final bubbleBorder = isDark ? Colors.white.withValues(alpha: 0.15) : const Color(0xFFE5E7EB);
    final plusBadgeBorder = isDark ? const Color(0xFF18181B) : Colors.white;

    return RepaintBoundary(
      child: SizedBox(
        width: 80,
        child: Column(
          children: [
            SizedBox(
              height: 84,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  GestureDetector(
                    onTap: () {
                      if (hasStories) {
                        _openUserStories(widget.currentUser?.username ?? '');
                      } else if (!hasNote) {
                        _openOwnNoteActionsSheet(ownNote);
                      }
                    },
                    child: hasStories
                        ? Container(
                            width: 74,
                            height: 74,
                            padding: const EdgeInsets.all(2.5),
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [Color(0xFF2563EB), Color(0xFF06B6D4)],
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF18181B) : Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: CircleAvatar(
                                radius: 31,
                                backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                                backgroundImage: resolvedAvatar.isNotEmpty
                                    ? CachedNetworkImageProvider(
                                        resolvedAvatar,
                                        maxWidth: 150,
                                        maxHeight: 150,
                                      )
                                    : null,
                              child: resolvedAvatar.isEmpty
                                  ? Text(
                                      widget.currentUser?.displayName.isNotEmpty == true
                                          ? widget.currentUser!.displayName[0].toUpperCase()
                                          : 'Me',
                                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                                        fontSize: 16.sp,
                                        fontWeight: FontWeight.w800,
                                        color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                        )
                      : Container(
                          width: 74,
                          height: 74,
                          alignment: Alignment.center,
                          child: CircleAvatar(
                            radius: 34,
                            backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                            backgroundImage: resolvedAvatar.isNotEmpty
                                ? CachedNetworkImageProvider(resolvedAvatar, maxWidth: 150, maxHeight: 150)
                                : null,
                            child: resolvedAvatar.isEmpty
                                ? Text(
                                    widget.currentUser?.displayName.isNotEmpty == true
                                        ? widget.currentUser!.displayName[0].toUpperCase()
                                        : 'Me',
                                    style: TextStyle(fontFamily: 'SF Pro Rounded',
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                ),
                if (hasNote)
                  Positioned(
                    top: 0,
                    left: -10,
                    right: -10,
                    child: Center(
                      child: GestureDetector(
                        onTap: () => _openOwnNoteActionsSheet(ownNote),
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: bubbleBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: bubbleBorder, width: 0.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: isDark ? Colors.black.withValues(alpha: 0.4) : Colors.black.withValues(alpha: 0.06),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1.5),
                                  ),
                                ],
                              ),
                              child: Text(
                                ownNote.text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontFamily: 'SF Pro Rounded',
                                  fontSize: 10.sp,
                                  fontWeight: FontWeight.w700,
                                  color: bubbleTextColor,
                                ),
                              ),
                            ),
                            if (showSnowCap)
                              Positioned(
                                top: -5,
                                left: 4,
                                right: 4,
                                child: IgnorePointer(
                                  child: SnowCapOverlay(
                                    height: 11,
                                    seed: 'own_${widget.currentUser?.id ?? 0}_${ownNote.text}',
                                    isPill: true,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  )
                else ...[
                  if (showSnowCap)
                    Positioned(
                      top: 6,
                      left: 8,
                      right: 8,
                      child: IgnorePointer(
                        child: SnowCapOverlay(
                          height: 14,
                          seed: 'own_avatar_${widget.currentUser?.id ?? 0}',
                        ),
                      ),
                    ),
                  Positioned(
                    right: 6,
                    bottom: 2,
                    child: GestureDetector(
                      onTap: () => _openOwnNoteActionsSheet(ownNote),
                      child: Container(
                        width: 21,
                        height: 21,
                        decoration: BoxDecoration(
                          color: const Color(0xFF2563EB),
                          shape: BoxShape.circle,
                          border: Border.all(color: plusBadgeBorder, width: 1.5),
                        ),
                        child: const Icon(
                          Icons.add,
                          color: Colors.white,
                          size: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: 6),
          Text(
            'Your note',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'SF Pro Rounded',
              fontSize: 11.sp,
              color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

  Widget _buildOtherNoteItem(UserNote note, {bool showSnowCap = false}) {
    final resolvedAvatar = ApiConfig.assetUrl(note.avatarUrl);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final userStories = widget.stories.where((s) => s.authorUsername.toLowerCase() == note.username.toLowerCase()).toList();
    final hasStories = userStories.isNotEmpty;

    final bubbleBg = isDark ? const Color(0xFF262626) : Colors.white;
    final bubbleTextColor = isDark ? Colors.white : const Color(0xFF111827);
    final bubbleBorder = isDark ? Colors.white.withValues(alpha: 0.15) : const Color(0xFFE5E7EB);
    final nameTextColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF111827);

    return RepaintBoundary(
      child: SizedBox(
        width: 80,
        child: Column(
          children: [
            SizedBox(
              height: 84,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  GestureDetector(
                    onTap: () {
                      if (hasStories) {
                        _openUserStories(note.username);
                      }
                    },
                    child: hasStories
                        ? Container(
                            width: 74,
                            height: 74,
                            padding: const EdgeInsets.all(2.5),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: showSnowCap
                                    ? const [Color(0xFFEF4444), Color(0xFF16A34A)]
                                    : const [Color(0xFFF97316), Color(0xFFEC4899)],
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(1.5),
                              decoration: BoxDecoration(
                                color: isDark ? const Color(0xFF18181B) : Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: CircleAvatar(
                                radius: 31,
                                backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                                backgroundImage: resolvedAvatar.isNotEmpty
                                    ? CachedNetworkImageProvider(
                                        resolvedAvatar,
                                        maxWidth: 150,
                                        maxHeight: 150,
                                      )
                                    : null,
                                child: resolvedAvatar.isEmpty
                                    ? Text(
                                        note.initials,
                                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                                          fontSize: 16.sp,
                                          fontWeight: FontWeight.w800,
                                          color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                          )
                        : Container(
                            width: 74,
                            height: 74,
                            alignment: Alignment.center,
                            child: CircleAvatar(
                              radius: 34,
                              backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                              backgroundImage: resolvedAvatar.isNotEmpty
                                  ? CachedNetworkImageProvider(
                                      resolvedAvatar,
                                      maxWidth: 150,
                                      maxHeight: 150,
                                    )
                                  : null,
                            child: resolvedAvatar.isEmpty
                                ? Text(
                                    note.initials,
                                    style: TextStyle(fontFamily: 'SF Pro Rounded',
                                      fontSize: 18.sp,
                                      fontWeight: FontWeight.w800,
                                      color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                ),
                Positioned(
                  top: 0,
                  left: -10,
                  right: -10,
                  child: Center(
                    child: GestureDetector(
                      onTap: () => _openReplyNoteDialog(note),
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: bubbleBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: bubbleBorder, width: 0.5),
                              boxShadow: [
                                BoxShadow(
                                  color: isDark ? Colors.black.withValues(alpha: 0.4) : Colors.black.withValues(alpha: 0.06),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1.5),
                                ),
                              ],
                            ),
                            child: Text(
                              note.text,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontFamily: 'SF Pro Rounded',
                                fontSize: 10.sp,
                                fontWeight: FontWeight.w700,
                                color: bubbleTextColor,
                              ),
                            ),
                          ),
                          if (showSnowCap)
                            Positioned(
                              top: -5,
                              left: 4,
                              right: 4,
                              child: IgnorePointer(
                                child: SnowCapOverlay(
                                  height: 11,
                                  seed: '${note.userId}_${note.username}_${note.text}',
                                  isPill: true,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: 6),
          Text(
            note.fullName.isNotEmpty ? note.fullName : '@${note.username}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'SF Pro Rounded',
              fontSize: 11.sp,
              color: nameTextColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

  void _openOwnNoteActionsSheet(UserNote? ownNote) {
    if (ownNote == null) {
      _showCreateNoteDialog();
      return;
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final titleColor = isDark ? Colors.white : const Color(0xFF111827);
    final quoteColor = isDark ? const Color(0xFFA1A1AA) : const Color(0xFF4B5563);
    final handleColor = isDark ? const Color(0xFF3F3F46) : const Color(0xFFE5E7EB);
    final actionColor = isDark ? Colors.white : const Color(0xFF111827);

    showModalBottomSheet(
      context: context,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: handleColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              SizedBox(height: 16),
              Text(
                'Your Note',
                style: TextStyle(fontFamily: 'SF Pro Rounded',
                  fontSize: 16.sp,
                  fontWeight: FontWeight.w800,
                  color: titleColor,
                ),
              ),
              SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  '"${ownNote.text}"',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontFamily: 'SF Pro Rounded',
                    fontSize: 13.sp,
                    fontStyle: FontStyle.italic,
                    color: quoteColor,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              ListTile(
                leading: const Icon(Icons.edit_outlined, color: Color(0xFF2563EB)),
                title: Text('Leave a new note', style: TextStyle(fontFamily: 'SF Pro Rounded', color: actionColor, fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.of(context).pop();
                  _showCreateNoteDialog(currentText: ownNote.text);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFDC2626)),
                title: Text('Delete note', style: TextStyle(fontFamily: 'SF Pro Rounded', color: const Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                onTap: () {
                  Navigator.of(context).pop();
                  _deleteNote();
                },
              ),
              SizedBox(height: 12),
            ],
          ),
        );
      },
    );
  }

  void _showCreateNoteDialog({String? currentText}) {
    final textController = TextEditingController(text: currentText);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final inputBg = isDark ? const Color(0xFF27272A) : const Color(0xFFF9FAFB);
    final inputBorder = isDark ? const Color(0xFF3F3F46) : const Color(0xFFE5E7EB);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final length = textController.text.length;
            return AlertDialog(
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Share a thought',
                style: TextStyle(fontFamily: 'SF Pro Rounded', fontWeight: FontWeight.w800, fontSize: 18.sp, color: textColor),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: textController,
                    maxLength: 60,
                    maxLines: 2,
                    autofocus: true,
                    style: TextStyle(fontFamily: 'SF Pro Rounded', color: textColor, fontSize: 14.sp),
                    onChanged: (val) {
                      setDialogState(() {});
                    },
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: inputBg,
                      hintText: "What's on your mind? (up to 60 characters)...",
                      hintStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 13.sp, color: const Color(0xFF9CA3AF)),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: inputBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: inputBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
                      ),
                      contentPadding: const EdgeInsets.all(12),
                      counterText: "",
                    ),
                  ),
                  SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '$length / 60',
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        fontSize: 12.sp,
                        color: length > 50 ? const Color(0xFFDC2626) : const Color(0xFF9CA3AF),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Cancel', style: TextStyle(fontFamily: 'SF Pro Rounded', color: const Color(0xFF9CA3AF))),
                ),
                ElevatedButton(
                  onPressed: textController.text.trim().isEmpty
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          _saveNote(textController.text.trim());
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    disabledBackgroundColor: const Color(0xFF2563EB).withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text('Share', style: TextStyle(fontFamily: 'SF Pro Rounded', color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _saveNote(String text) async {
    final myId = widget.currentUser?.id ?? AuthService.currentUserIdSync;
    // Dynamic optimistic local update
    final optimisticNote = UserNote(
      userId: myId,
      username: widget.currentUser?.username ?? '',
      fullName: widget.currentUser?.displayName ?? '',
      avatarUrl: widget.currentUser?.avatarUrl ?? '',
      text: text,
      createdAt: DateTime.now().toIso8601String(),
      expiresAt: DateTime.now().add(const Duration(hours: 24)).toIso8601String(),
    );
    final optimisticList = List<UserNote>.from(widget.notes)
      ..removeWhere((n) => n.userId == myId)
      ..insert(0, optimisticNote);
    widget.onNotesChanged(optimisticList);

    final note = await widget.feedService.saveUserNote(text);
    if (note != null) {
      if (mounted) {
        final confirmedList = List<UserNote>.from(widget.notes)
          ..removeWhere((n) => n.userId == myId)
          ..insert(0, note);
        widget.onNotesChanged(confirmedList);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Note shared!')),
        );
      }
    } else {
      widget.onReloadNotes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to share note.')),
        );
      }
    }
  }

  void _deleteNote() async {
    final myId = widget.currentUser?.id ?? AuthService.currentUserIdSync;
    // Dynamic optimistic local update
    final updatedList = List<UserNote>.from(widget.notes)
      ..removeWhere((n) => n.userId == myId);
    widget.onNotesChanged(updatedList);

    final ok = await widget.feedService.deleteUserNote();
    if (ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Note deleted.')),
        );
      }
    } else {
      widget.onReloadNotes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to delete note.')),
        );
      }
    }
  }

  void _openReplyNoteDialog(UserNote note) {
    final replyController = TextEditingController();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);
    final quoteBg = isDark ? const Color(0xFF27272A) : const Color(0xFFF3F4F6);
    final quoteTextColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151);
    final inputBg = isDark ? const Color(0xFF27272A) : const Color(0xFFF9FAFB);
    final inputBorder = isDark ? const Color(0xFF3F3F46) : const Color(0xFFE5E7EB);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: dialogBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundColor: isDark ? const Color(0xFF2D2E30) : const Color(0xFFE5E7EB),
                        backgroundImage: note.avatarUrl.isNotEmpty
                            ? NetworkImage(ApiConfig.assetUrl(note.avatarUrl))
                            : null,
                        child: note.avatarUrl.isEmpty
                            ? Text(
                                note.initials,
                                style: TextStyle(fontFamily: 'SF Pro Rounded',
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w700,
                                  color: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
                                ),
                              )
                            : null,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                           crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              note.fullName.isNotEmpty ? note.fullName : '@${note.username}',
                              style: TextStyle(fontFamily: 'SF Pro Rounded',
                                fontSize: 13.sp,
                                fontWeight: FontWeight.w800,
                                color: textColor,
                              ),
                            ),
                            SizedBox(height: 2),
                            Text(
                              '@${note.username}',
                              style: TextStyle(fontFamily: 'SF Pro Rounded',
                                fontSize: 11.sp,
                                color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: quoteBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      note.text,
                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                        fontSize: 13.sp,
                        fontStyle: FontStyle.italic,
                        color: quoteTextColor,
                      ),
                    ),
                  ),
                  SizedBox(height: 16),
                  TextField(
                    controller: replyController,
                    autofocus: true,
                    style: TextStyle(fontFamily: 'SF Pro Rounded', color: textColor, fontSize: 14.sp),
                    onChanged: (val) => setDialogState(() {}),
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: inputBg,
                      hintText: 'Send message...',
                      hintStyle: TextStyle(fontFamily: 'SF Pro Rounded', fontSize: 13.sp, color: const Color(0xFF9CA3AF)),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: inputBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: inputBorder),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFF2563EB), width: 1.5),
                      ),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text('Cancel', style: TextStyle(fontFamily: 'SF Pro Rounded', color: const Color(0xFF9CA3AF))),
                ),
                ElevatedButton(
                  onPressed: replyController.text.trim().isEmpty
                      ? null
                      : () {
                          Navigator.of(context).pop();
                          _replyToNote(note, replyController.text.trim());
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    disabledBackgroundColor: const Color(0xFF2563EB).withValues(alpha: 0.4),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text('Send', style: TextStyle(fontFamily: 'SF Pro Rounded', color: Colors.white, fontWeight: FontWeight.w700)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _replyToNote(UserNote note, String replyText) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(child: CircularProgressIndicator()),
    );

    try {
      final thread = await widget.feedService.startMessageThread(note.username, targetUserId: note.userId);
      if (thread != null) {
        final messageBody = 'Replying to your note "${note.text}":\n\n$replyText';
        final message = await widget.feedService.sendDirectMessage(thread.id, messageBody);
        
        if (mounted) Navigator.of(context).pop(); // dismiss loading

        if (message != null && mounted) {
          widget.onOpenThread(thread);
        } else if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to send reply.')),
          );
        }
      } else {
        if (mounted) Navigator.of(context).pop(); // dismiss loading
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to start chat.')),
          );
        }
      }
    } catch (_) {
      if (mounted) Navigator.of(context).pop(); // dismiss loading
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Error replying to note.')),
        );
      }
    }
  }

}
