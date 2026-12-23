import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../../config/api_config.dart';
import '../../models/post.dart';
import '../../services/conversation_theme.dart';
import '../../services/feed_service.dart';
import '../../services/message_sound_service.dart';
import '../../services/tencent_chat_service.dart';
import '../../utils/emoji_presentation.dart';
import '../../widgets/inapp_camera_sheet.dart';
import '../../widgets/smooth_bottom_sheet.dart';

class MessageComposer extends StatefulWidget {
  const MessageComposer({
    super.key,
    required this.thread,
    required this.theme,
    required this.feedService,
    this.replyTarget,
    this.editingTarget,
    this.replyingGhostPost,
    required this.onClearReplyTarget,
    required this.onClearEditTarget,
    required this.onClearGhostPost,
    required this.onMessagesSent,
    required this.onMessageEdited,
  });

  final MessageThread? thread;
  final ConversationTheme theme;
  final FeedService feedService;
  final DirectMessage? replyTarget;
  final DirectMessage? editingTarget;
  final Post? replyingGhostPost;
  final VoidCallback onClearReplyTarget;
  final VoidCallback onClearEditTarget;
  final VoidCallback onClearGhostPost;
  final ValueChanged<List<DirectMessage>> onMessagesSent;
  final void Function(int messageId, String newBody) onMessageEdited;

  @override
  State<MessageComposer> createState() => _MessageComposerState();
}

class _MessageComposerState extends State<MessageComposer> {
  final TextEditingController _controller = TextEditingController();
  final ValueNotifier<bool> _hasTextNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> _recordingSecondsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<List<double>> _amplitudesNotifier =
      ValueNotifier<List<double>>(const <double>[]);

  final ImagePicker _imagePicker = ImagePicker();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final List<PendingMessageAttachment> _pendingAttachments =
      <PendingMessageAttachment>[];

  bool _isSending = false;
  bool _isRecording = false;
  Timer? _recordingTimer;
  StreamSubscription<Amplitude>? _amplitudeSub;
  Timer? _typingStopDebounce;
  bool _iAmTyping = false;

  @override
  void initState() {
    super.initState();
    if (widget.editingTarget != null) {
      _controller.text = widget.editingTarget!.body;
      _controller.selection = TextSelection.fromPosition(
        TextPosition(offset: _controller.text.length),
      );
      _hasTextNotifier.value = _controller.text.trim().isNotEmpty;
    }
  }

  @override
  void didUpdateWidget(covariant MessageComposer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.editingTarget?.id != widget.editingTarget?.id) {
      if (widget.editingTarget != null) {
        _controller.text = widget.editingTarget!.body;
        _controller.selection = TextSelection.fromPosition(
          TextPosition(offset: _controller.text.length),
        );
        _hasTextNotifier.value = _controller.text.trim().isNotEmpty;
      } else if (oldWidget.editingTarget != null) {
        _controller.clear();
        _hasTextNotifier.value = false;
      }
    }
  }

  @override
  void dispose() {
    _stopRecordingTimer();
    final t = widget.thread;
    if (t != null && _iAmTyping) {
      widget.feedService.emitTyping(t.id, false);
    }
    _typingStopDebounce?.cancel();
    unawaited(_audioRecorder.dispose());
    _controller.dispose();
    _hasTextNotifier.dispose();
    _recordingSecondsNotifier.dispose();
    _amplitudesNotifier.dispose();
    super.dispose();
  }

  void _onComposerChanged(String text) {
    final hasText = text.trim().isNotEmpty;
    if (_hasTextNotifier.value != hasText) {
      _hasTextNotifier.value = hasText;
    }

    final t = widget.thread;
    if (t == null) return;
    if (text.isNotEmpty) {
      if (!_iAmTyping) {
        _iAmTyping = true;
        widget.feedService.emitTyping(t.id, true);
      }
      _typingStopDebounce?.cancel();
      _typingStopDebounce = Timer(const Duration(seconds: 2), () {
        if (_iAmTyping) {
          _iAmTyping = false;
          widget.feedService.emitTyping(t.id, false);
        }
      });
    } else if (_iAmTyping) {
      _typingStopDebounce?.cancel();
      _iAmTyping = false;
      widget.feedService.emitTyping(t.id, false);
    }
  }

  void _showAttachmentPickerModal() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : const Color(0xFF111827);

    KatsBottomSheet.showCustom<void>(
      context,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Share Content',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
              color: textColor,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _AttachmentOptionTile(
                icon: Icons.image_rounded,
                label: 'Photos',
                color: const Color(0xFF3B82F6),
                onTap: () {
                  Navigator.of(context).pop();
                  _pickGalleryImages();
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.camera_alt_rounded,
                label: 'Camera',
                color: const Color(0xFF10B981),
                onTap: () {
                  Navigator.of(context).pop();
                  _pickCameraImage();
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.mic_rounded,
                label: 'Voice',
                color: const Color(0xFFEF4444),
                onTap: () {
                  Navigator.of(context).pop();
                  _toggleRecording();
                },
              ),
              _AttachmentOptionTile(
                icon: Icons.folder_rounded,
                label: 'Files',
                color: widget.theme.accent,
                onTap: () {
                  Navigator.of(context).pop();
                  _pickFiles();
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _pickFiles() async {
    final result = await FilePicker.pickFiles(allowMultiple: true);
    if (result == null) return;

    for (final file in result.files) {
      final path = file.path;
      if (path == null || path.isEmpty) continue;
      final mime = lookupMimeType(path) ?? 'application/octet-stream';
      final detectedType = mime.startsWith('image/')
          ? 'image'
          : (mime.startsWith('video/')
              ? 'video'
              : (mime.startsWith('audio/') ? 'audio' : 'file'));
      await _addPendingAttachment(
        path: path,
        name: file.name,
        size: file.size,
        mime: mime,
        type: detectedType,
      );
    }
  }

  Future<void> _pickCameraImage() async {
    try {
      final file = await InAppCameraScreen.show(context);
      if (file != null && await file.exists()) {
        final size = await file.length();
        final name = file.path.split('/').last.split('\\').last;
        await _addPendingAttachment(
          path: file.path,
          name: name,
          size: size,
          mime: lookupMimeType(file.path) ?? 'image/jpeg',
          type: 'image',
        );
        return;
      }
    } catch (e) {
      debugPrint('[InAppCamera Error] $e - Retrying with image_picker...');
    }

    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 92,
      );
      if (image == null) return;
      await _addXFileAttachment(image, type: 'image');
    } catch (e) {
      debugPrint('[Camera Error] $e - Retrying photo picker fallback...');
      try {
        final galleryImage = await _imagePicker.pickImage(
          source: ImageSource.gallery,
          imageQuality: 92,
        );
        if (galleryImage == null) return;
        await _addXFileAttachment(galleryImage, type: 'image');
      } catch (e2) {
        debugPrint('[Camera/Gallery Error] $e2');
        _showComposerMessage('Unable to access camera or gallery.');
      }
    }
  }

  Future<void> _pickGalleryImages() async {
    try {
      final images = await _imagePicker.pickMultiImage(imageQuality: 92);
      for (final image in images) {
        await _addXFileAttachment(image, type: 'image');
      }
    } catch (e) {
      debugPrint('[Gallery Error] Failed to pick images: $e');
      _showComposerMessage(
        'Unable to access photos. Please check storage permissions.',
      );
    }
  }

  void _startRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingSecondsNotifier.value = 0;
    _amplitudesNotifier.value = const <double>[];
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (mounted && _isRecording) {
        _recordingSecondsNotifier.value = _recordingSecondsNotifier.value + 1;
      }
    });
  }

  void _stopRecordingTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = null;
    _amplitudeSub?.cancel();
    _amplitudeSub = null;
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      final recSecs = _recordingSecondsNotifier.value;
      _stopRecordingTimer();
      final path = await _audioRecorder.stop();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
      });
      if (path == null || path.isEmpty) return;
      final file = File(path);
      final size = await file.length();
      final finalDurationSecs = recSecs > 0 ? recSecs : 1;
      await _addPendingAttachment(
        path: path,
        name: 'Voice message (${finalDurationSecs}s).m4a',
        size: size,
        mime: 'audio/mp4',
        type: 'audio',
      );
      return;
    }

    final hasPermission = await _audioRecorder.hasPermission();
    if (!hasPermission) {
      _showComposerMessage('Microphone permission is required.');
      return;
    }

    final directory = await getTemporaryDirectory();
    final path =
        '${directory.path}/katsklub-voice-${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _audioRecorder.start(
      const RecordConfig(encoder: AudioEncoder.aacLc),
      path: path,
    );
    if (!mounted) return;
    setState(() {
      _isRecording = true;
    });
    _startRecordingTimer();

    _amplitudeSub = _audioRecorder
        .onAmplitudeChanged(const Duration(milliseconds: 80))
        .listen((amp) {
      if (mounted && _isRecording) {
        final normalized = ((amp.current + 60.0) / 60.0).clamp(0.15, 1.0);
        final next = List<double>.from(_amplitudesNotifier.value);
        if (next.length >= 22) {
          next.removeAt(0);
        }
        next.add(normalized);
        _amplitudesNotifier.value = next;
      }
    });
  }

  Future<void> _addXFileAttachment(
    XFile file, {
    required String type,
  }) async {
    final size = await file.length();
    await _addPendingAttachment(
      path: file.path,
      name: file.name,
      size: size,
      mime: file.mimeType ??
          lookupMimeType(file.path) ??
          'application/octet-stream',
      type: type,
    );
  }

  Future<void> _addPendingAttachment({
    required String path,
    required String name,
    required int size,
    required String mime,
    required String type,
  }) async {
    final maxBytes = TencentChatService.maxBytesForType(type);
    if (size > maxBytes) {
      _showComposerMessage(TencentChatService.limitExceededMessage(type));
      return;
    }
    if (!mounted) return;
    setState(() {
      _pendingAttachments.add(
        PendingMessageAttachment(
          path: path,
          name: name,
          size: size,
          mime: mime,
          type: type,
        ),
      );
    });
  }

  void _showComposerMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _send() async {
    final thread = widget.thread;
    String body = _controller.text.trim();
    if (thread == null || _isSending) return;

    final editingTarget = widget.editingTarget;
    if (editingTarget != null) {
      if (body.isEmpty) return;
      setState(() => _isSending = true);
      try {
        final ok =
            await widget.feedService.editDirectMessage(editingTarget.id, body);
        if (!mounted) return;
        if (ok) {
          _controller.clear();
          _hasTextNotifier.value = false;
          widget.onMessageEdited(editingTarget.id, body);
        } else {
          _showComposerMessage('Failed to edit message.');
        }
      } catch (_) {
        if (mounted) _showComposerMessage('Failed to edit message.');
      } finally {
        if (mounted) setState(() => _isSending = false);
      }
      return;
    }

    if (widget.replyingGhostPost != null) {
      final postText = widget.replyingGhostPost!.text;
      final textPreview =
          postText.length > 60 ? '${postText.substring(0, 60)}...' : postText;
      body = '👻 Replied to ghost post: "$textPreview"\n\n$body';
    }
    final attachments =
        List<PendingMessageAttachment>.from(_pendingAttachments);
    if (body.isEmpty && attachments.isEmpty && !_isRecording) {
      return;
    }

    if (_isRecording) {
      await _toggleRecording();
      if (!mounted) return;
      attachments
        ..clear()
        ..addAll(_pendingAttachments);
      if (body.isEmpty && attachments.isEmpty) {
        return;
      }
    }

    _typingStopDebounce?.cancel();
    if (_iAmTyping) {
      _iAmTyping = false;
      widget.feedService.emitTyping(thread.id, false);
    }

    setState(() {
      _isSending = true;
    });

    final sentMessages = <DirectMessage>[];
    bool failed = false;
    String? customError;
    final replyTarget = widget.replyTarget;
    final replyToId = replyTarget?.id;
    final replyToExternalMsgId =
        (replyTarget?.externalMsgId ?? '').trim().isNotEmpty
            ? replyTarget!.externalMsgId!.trim()
            : null;

    final peerUserId = (!thread.isGroup) ? (thread.otherUser.id ?? '').trim() : '';
    final isBot =
        (thread.otherUser.username ?? '').trim().toLowerCase() == 'katswipe';
    final useTencentTransport =
        TencentChatService.instance.isReady && peerUserId.isNotEmpty && !isBot;

    try {
      bool handledByTencent = false;

      if (useTencentTransport) {
        Map<String, dynamic>? replyPreview;
        if (replyTarget != null) {
          final rawReplyBody = replyTarget.body.trim();
          final previewBody = rawReplyBody.length > 200
              ? '${rawReplyBody.substring(0, 200)}...'
              : rawReplyBody;
          replyPreview = <String, dynamic>{
            'id': replyTarget.id,
            'body': previewBody,
            'senderId': replyTarget.sender.id ?? '',
            'senderDisplayName': replyTarget.sender.displayName.isNotEmpty
                ? replyTarget.sender.displayName
                : (replyTarget.sender.username ?? ''),
          };
        }
        final bridgeMeta = <String, dynamic>{
          'threadId': '${thread.id}',
          // Photos and their caption travel as separate Tencent messages; this
          // lets the backend recall all of them when the message is unsent.
          'batchId': '${DateTime.now().microsecondsSinceEpoch}',
          if (replyToId != null && replyToId > 0) 'replyToId': '$replyToId',
          if (replyToExternalMsgId != null)
            'replyToExternalMsgId': replyToExternalMsgId,
          if (replyPreview != null) 'replyTo': replyPreview,
        };

        if (attachments.isEmpty) {
          final res = await TencentChatService.instance.sendTextMessage(
            receiverUserId: peerUserId,
            threadId: thread.id,
            text: body,
            cloudCustomData: bridgeMeta,
          );
          if (res.ok) {
            handledByTencent = true;
            DirectMessage? finalMsg = res.mappedMessage;
            if ((res.tencentMsgId ?? '').isNotEmpty) {
              final mirrored = await widget.feedService.mirrorTencentMessage(
                threadId: thread.id,
                recipientUserId: peerUserId,
                tencentMsgId: res.tencentMsgId!,
                body: body,
                replyToMessageId: replyToId,
                replyToExternalMsgId: replyToExternalMsgId,
              );
              if (mirrored != null) finalMsg = mirrored;
            }
            if (finalMsg != null) sentMessages.add(finalMsg);
          }
        } else {
          // Upload each attachment directly through Tencent Cloud Chat SDK (NOT R2)
          final uploadedAttachments = <Map<String, dynamic>>[];
          String? firstTencentMsgId;
          DirectMessage? fallbackMapped;
          bool allUploadsOk = true;

          for (final att in attachments) {
            final t = att.type.trim().toLowerCase();
            TencentSendResult res;
            if (t == 'image') {
              res = await TencentChatService.instance.sendImageMessage(
                receiverUserId: peerUserId,
                threadId: thread.id,
                imagePath: att.path,
                imageName: att.name,
                cloudCustomData: bridgeMeta,
              );
            } else if (t == 'audio' || t == 'voice') {
              final durMatch = RegExp(r'\((\d+)s\)').firstMatch(att.name);
              final durSecs = int.tryParse(durMatch?.group(1) ?? '') ?? 1;
              res = await TencentChatService.instance.sendVoiceMessage(
                receiverUserId: peerUserId,
                threadId: thread.id,
                soundPath: att.path,
                durationSeconds: durSecs,
                displayName: att.name,
                cloudCustomData: bridgeMeta,
              );
            } else if (t == 'video') {
              res = await TencentChatService.instance.sendVideoMessage(
                receiverUserId: peerUserId,
                threadId: thread.id,
                videoPath: att.path,
                fileName: att.name,
                cloudCustomData: bridgeMeta,
              );
            } else {
              res = await TencentChatService.instance.sendFileMessage(
                receiverUserId: peerUserId,
                threadId: thread.id,
                filePath: att.path,
                fileName: att.name,
                cloudCustomData: bridgeMeta,
              );
            }

            if (!res.ok) {
              allUploadsOk = false;
              customError = res.error;
              break;
            }
            firstTencentMsgId ??= res.tencentMsgId;
            fallbackMapped ??= res.mappedMessage;
            uploadedAttachments.addAll(res.uploadedAttachments);
          }

          if (allUploadsOk && body.isNotEmpty) {
            await TencentChatService.instance.sendTextMessage(
              receiverUserId: peerUserId,
              threadId: thread.id,
              text: body,
              cloudCustomData: bridgeMeta,
            );
          }

          if (allUploadsOk) {
            handledByTencent = true;
            DirectMessage? finalMsg = fallbackMapped;
            if ((firstTencentMsgId ?? '').isNotEmpty) {
              final mirrored = await widget.feedService.mirrorTencentMessage(
                threadId: thread.id,
                recipientUserId: peerUserId,
                tencentMsgId: firstTencentMsgId!,
                body: body,
                attachments: uploadedAttachments,
                replyToMessageId: replyToId,
                replyToExternalMsgId: replyToExternalMsgId,
              );
              if (mirrored != null) finalMsg = mirrored;
            }
            if (finalMsg != null) sentMessages.add(finalMsg);
          }
        }
      }

      // Automatic fallback to Socket.IO / REST DM if Tencent is disabled, not logged in, or failed
      if (!handledByTencent) {
        if (attachments.isEmpty) {
          final message = await widget.feedService.sendDirectMessage(
            thread.id,
            body,
            replyToMessageId: replyToId,
            replyToExternalMsgId: replyToExternalMsgId,
          );
          if (message != null) {
            sentMessages.add(message);
          } else {
            failed = true;
          }
        } else {
          final attachmentItems = <Map<String, String>>[];
          for (final attachment in attachments) {
            attachmentItems.add(await attachment.toRequestMap());
          }
          final message = await widget.feedService.sendDirectMessage(
            thread.id,
            body,
            attachmentItems: attachmentItems,
            replyToMessageId: replyToId,
            replyToExternalMsgId: replyToExternalMsgId,
          );
          if (message != null) {
            sentMessages.add(message);
          } else {
            failed = true;
          }
        }
      }
    } catch (_) {
      failed = true;
    }

    if (!mounted) return;

    setState(() {
      _isSending = false;
      if (!failed) {
        _controller.clear();
        _hasTextNotifier.value = false;
        _pendingAttachments.clear();
      }
    });

    if (!failed && sentMessages.isNotEmpty) {
      widget.onMessagesSent(sentMessages);
      MessageSoundService.playOutgoing();
    }
    if (failed) {
      _showComposerMessage(
        customError ??
            (attachments.isNotEmpty
                ? 'Unable to send attachment.'
                : 'Unable to send message.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isKatswipeBot =
        widget.thread?.otherUser.username?.toLowerCase() == 'katswipe';
    if (isKatswipeBot) {
      final isDarkBot = Theme.of(context).brightness == Brightness.dark;
      return SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: isDarkBot ? const Color(0xFF18191A) : Colors.white,
            border: Border(
              top: BorderSide(
                color: isDarkBot
                    ? const Color(0xFF2C2D30)
                    : Colors.grey.shade200,
                width: 1,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.info_outline_rounded,
                color:
                    isDarkBot ? Colors.grey.shade400 : Colors.grey.shade500,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This is an automated system account. Replies are disabled.',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: isDarkBot
                        ? Colors.grey.shade300
                        : Colors.grey.shade600,
                    fontSize: 13.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final isDarkComposer = Theme.of(context).brightness == Brightness.dark;
    final inputBg =
        isDarkComposer ? const Color(0xFF242526) : const Color(0xFFF0F2F5);
    final inputBorder =
        isDarkComposer ? const Color(0xFF383A40) : const Color(0xFFE4E6EB);

    const sendGradient = LinearGradient(
      colors: [Color(0xFFFF7A59), Color(0xFFFF5252)],
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
    );

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.editingTarget != null)
              _EditingMessageBar(
                target: widget.editingTarget!,
                accent: const Color(0xFFFF7A59),
                onClose: _isSending ? null : widget.onClearEditTarget,
              ),
            if (widget.replyTarget != null)
              _ReplyingToBar(
                target: widget.replyTarget!,
                accent: const Color(0xFFFF7A59),
                onClose: _isSending ? null : widget.onClearReplyTarget,
              ),
            if (widget.replyingGhostPost != null)
              _GhostPostReplyBar(
                post: widget.replyingGhostPost!,
                accent: const Color(0xFFFF7A59),
                onClose: _isSending ? null : widget.onClearGhostPost,
              ),
            if (_pendingAttachments.isNotEmpty)
              _AttachmentPreviewStrip(
                attachments: _pendingAttachments,
                onRemove: _isSending
                    ? null
                    : (index) {
                        setState(() => _pendingAttachments.removeAt(index));
                      },
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: inputBg,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: inputBorder,
                        width: 1,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _ComposerActionButton(
                          icon: Icons.add_circle_outline_rounded,
                          tooltip: 'Attach media or files',
                          color: const Color(0xFFFF7A59),
                          onPressed:
                              _isSending ? null : _showAttachmentPickerModal,
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: _hasTextNotifier,
                          builder: (context, hasText, _) {
                            if (hasText) return const SizedBox.shrink();
                            return Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _ComposerActionButton(
                                  icon: Icons.image_outlined,
                                  tooltip: 'Photos',
                                  color: isDarkComposer
                                      ? const Color(0xFF9CA3AF)
                                      : const Color(0xFF64748B),
                                  onPressed:
                                      _isSending ? null : _pickGalleryImages,
                                ),
                                _ComposerActionButton(
                                  icon: Icons.camera_alt_outlined,
                                  tooltip: 'Camera',
                                  color: isDarkComposer
                                      ? const Color(0xFF9CA3AF)
                                      : const Color(0xFF64748B),
                                  onPressed:
                                      _isSending ? null : _pickCameraImage,
                                ),
                                _ComposerActionButton(
                                  icon: _isRecording
                                      ? Icons.stop_circle_outlined
                                      : Icons.mic_none_rounded,
                                  tooltip: _isRecording ? 'Stop' : 'Record',
                                  color: _isRecording
                                      ? const Color(0xFFDC2626)
                                      : (isDarkComposer
                                          ? const Color(0xFF9CA3AF)
                                          : const Color(0xFF64748B)),
                                  onPressed:
                                      _isSending ? null : _toggleRecording,
                                ),
                              ],
                            );
                          },
                        ),
                        if (_isRecording) ...[
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.fiber_manual_record,
                                    color: Color(0xFFEF4444),
                                    size: 14,
                                  ),
                                  const SizedBox(width: 6),
                                  ValueListenableBuilder<int>(
                                    valueListenable: _recordingSecondsNotifier,
                                    builder: (context, secs, _) {
                                      return Text(
                                        '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}',
                                        style: TextStyle(
                                          fontFamily: 'SF Pro Rounded',
                                          color: isDarkComposer
                                              ? Colors.white
                                              : Colors.black87,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.sp,
                                        ),
                                      );
                                    },
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: RepaintBoundary(
                                      child: SizedBox(
                                        height: 18,
                                        child: ValueListenableBuilder<
                                            List<double>>(
                                          valueListenable: _amplitudesNotifier,
                                          builder: (context, amps, _) {
                                            return Row(
                                              children: List.generate(
                                                amps.isEmpty
                                                    ? 16
                                                    : amps.length,
                                                (idx) {
                                                  final h = amps.isEmpty
                                                      ? 6.0
                                                      : (amps[idx] * 18.0);
                                                  return Expanded(
                                                    child: Container(
                                                      margin: const EdgeInsets
                                                          .symmetric(
                                                        horizontal: 1.0,
                                                      ),
                                                      height: h,
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFFEF4444,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(2),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ] else ...[
                          const SizedBox(width: 4),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: TextField(
                                controller: _controller,
                                minLines: 1,
                                maxLines: 4,
                                textInputAction: TextInputAction.newline,
                                onChanged: _onComposerChanged,
                                inputFormatters: [EmojiPresentationFormatter()],
                                style: TextStyle(
                                  fontFamily: 'SF Pro Rounded',
                                  color:
                                      Theme.of(context).colorScheme.onSurface,
                                  fontSize: 13.sp,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: -0.15,
                                  height: 1.33,
                                ),
                                decoration: InputDecoration(
                                  hintText: 'Write a message...',
                                  hintStyle: TextStyle(
                                    fontFamily: 'SF Pro Rounded',
                                    fontSize: 13.sp,
                                    fontWeight: FontWeight.w400,
                                    letterSpacing: -0.15,
                                    color: isDarkComposer
                                        ? const Color(0xFF9CA3AF)
                                        : const Color(0xFF94A3B8),
                                  ),
                                  isDense: true,
                                  border: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  decoration: BoxDecoration(
                    gradient: sendGradient,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color:
                            const Color(0xFFFF7A59).withValues(alpha: 0.35),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: IconButton(
                    onPressed: _isSending ? null : _send,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.transparent,
                      foregroundColor: Colors.white,
                      disabledForegroundColor:
                          Colors.white.withValues(alpha: 0.6),
                      fixedSize: const Size(44, 44),
                      minimumSize: const Size(44, 44),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: _isSending
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ComposerActionButton extends StatelessWidget {
  const _ComposerActionButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: color,
        fixedSize: const Size(32, 38),
        minimumSize: const Size(32, 38),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: Icon(icon, size: 23),
    );
  }
}

class _AttachmentOptionTile extends StatelessWidget {
  const _AttachmentOptionTile({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFE4E6EB) : const Color(0xFF374151);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: color.withValues(alpha: isDark ? 0.18 : 0.12),
                shape: BoxShape.circle,
                border: Border.all(
                  color: color.withValues(alpha: 0.25),
                  width: 1,
                ),
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(height: 8),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'SF Pro Rounded',
                fontSize: 12.sp,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PendingMessageAttachment {
  const PendingMessageAttachment({
    required this.path,
    required this.name,
    required this.size,
    required this.mime,
    required this.type,
  });

  final String path;
  final String name;
  final int size;
  final String mime;
  final String type;

  bool get isImage => type == 'image' || mime.startsWith('image/');
  bool get isAudio => type == 'audio' || mime.startsWith('audio/');

  Future<String> toDataUrl() async {
    final bytes = await File(path).readAsBytes();
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<Map<String, String>> toRequestMap() async {
    return <String, String>{
      'dataUrl': await toDataUrl(),
      'type': type,
      'name': name,
      'mime': mime,
    };
  }
}

class _AttachmentPreviewStrip extends StatelessWidget {
  const _AttachmentPreviewStrip({
    required this.attachments,
    required this.onRemove,
  });

  final List<PendingMessageAttachment> attachments;
  final ValueChanged<int>? onRemove;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 74,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(left: 12, right: 12, top: 6, bottom: 4),
        itemCount: attachments.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final attachment = attachments[index];
          return _PendingAttachmentTile(
            attachment: attachment,
            onRemove: onRemove == null ? null : () => onRemove!(index),
          );
        },
      ),
    );
  }
}

class _PendingAttachmentTile extends StatelessWidget {
  const _PendingAttachmentTile({
    required this.attachment,
    required this.onRemove,
  });

  final PendingMessageAttachment attachment;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final label = attachment.isAudio ? 'Voice message' : attachment.name;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (attachment.isImage) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 62,
            height: 62,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark ? const Color(0xFF374151) : const Color(0xFFE5E7EB),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 4,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(attachment.path),
                width: 62,
                height: 62,
                cacheWidth: 186,
                cacheHeight: 186,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  color: const Color(0xFFF3F4F6),
                  child: const Icon(Icons.image_outlined, color: Colors.grey, size: 24),
                ),
              ),
            ),
          ),
          Positioned(
            top: -6,
            right: -6,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xFF1F2937),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black26,
                      blurRadius: 2,
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.close_rounded,
                  size: 13,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          constraints: const BoxConstraints(maxWidth: 160),
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1F2937) : const Color(0xFFF3F4F6),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isDark ? const Color(0xFF374151) : const Color(0xFFE5E7EB),
            ),
          ),
          child: _AttachmentIconLabel(
            icon: attachment.isAudio
                ? Icons.mic_none_rounded
                : Icons.insert_drive_file_outlined,
            label: label,
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            onTap: onRemove,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: const Color(0xFF1F2937),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 2,
                  ),
                ],
              ),
              child: const Icon(
                Icons.close_rounded,
                size: 13,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AttachmentIconLabel extends StatelessWidget {
  const _AttachmentIconLabel({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF374151), size: 22),
        SizedBox(width: 7),
        Expanded(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontFamily: 'SF Pro Rounded',
              color: Color(0xFF111827),
              fontSize: 12.sp,
              fontWeight: FontWeight.w700,
              height: 1.15,
            ),
          ),
        ),
      ],
    );
  }
}


class _ReplyingToBar extends StatelessWidget {
  const _ReplyingToBar({
    required this.target,
    required this.accent,
    this.onClose,
  });

  final DirectMessage target;
  final Color accent;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final senderFull = target.sender.fullName ?? '';
    final senderUsername = target.sender.username ?? '';
    final senderName = target.sentByMe
        ? 'yourself'
        : (senderFull.isNotEmpty ? senderFull : senderUsername);

    final hasImage = target.attachments.any((a) => a.isImage);
    final hasAudio = target.attachments.any((a) => a.isAudio);
    final firstImage = hasImage ? target.attachments.firstWhere((a) => a.isImage) : null;

    final preview = target.body.trim().isNotEmpty
        ? target.body.trim()
        : (hasAudio ? '🎙️ Voice note' : (hasImage ? '📷 Photo' : (target.attachments.isNotEmpty ? '📁 Attachment' : '')));

    final containerBg = isDark
        ? const Color(0xFF1E1F21)
        : const Color(0xFFF3F4F6);
    final borderColor = isDark
        ? const Color(0xFF383A40)
        : const Color(0xFFE4E6EB);
    final subtextColor = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 32,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Icon(Icons.reply_rounded, size: 18, color: accent),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Replying to $senderName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: accent,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: subtextColor,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          if (firstImage != null && firstImage.url.isNotEmpty) ...[
            const SizedBox(width: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: SizedBox(
                width: 34,
                height: 34,
                child: CachedNetworkImage(
                  imageUrl: ApiConfig.assetUrl(firstImage.url),
                  memCacheWidth: 102,
                  memCacheHeight: 102,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => Container(
                    color: Colors.grey[800],
                    child: const Icon(Icons.image_outlined, size: 16, color: Colors.white70),
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 4),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GhostPostReplyBar extends StatelessWidget {
  const _GhostPostReplyBar({
    required this.post,
    required this.accent,
    this.onClose,
  });

  final Post post;
  final Color accent;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final authorName = post.authorFullName.isNotEmpty 
        ? post.authorFullName 
        : post.authorUsername;
    final preview = post.text.trim();
    final containerBg = isDark ? const Color(0xFF1E1625) : const Color(0xFFF9F7FC);
    final borderColor = isDark ? const Color(0xFF382A40) : const Color(0xFFEDE4F5);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 32,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFFF7A59),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const Text('👻 ', style: TextStyle(fontSize: 14)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Replying to $authorName's ghost post",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFFFF7A59),
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (preview.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    preview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
                      fontSize: 12.sp,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EditingMessageBar extends StatelessWidget {
  const _EditingMessageBar({
    required this.target,
    required this.accent,
    required this.onClose,
  });

  final DirectMessage target;
  final Color accent;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final containerBg = isDark ? const Color(0xFF1E1F21) : const Color(0xFFF3F4F6);
    final borderColor = isDark ? const Color(0xFF383A40) : const Color(0xFFE4E6EB);
    final subtextColor = isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: containerBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      child: Row(
        children: [
          Container(
            width: 3.5,
            height: 32,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          Icon(Icons.edit_rounded, size: 17, color: accent),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Editing Message',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: accent,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  target.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: subtextColor,
                    fontSize: 12.sp,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: onClose,
            borderRadius: BorderRadius.circular(999),
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: isDark ? Colors.white70 : Colors.black54,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
