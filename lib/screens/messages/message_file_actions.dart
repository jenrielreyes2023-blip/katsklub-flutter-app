import 'dart:async';
import 'dart:typed_data';

import 'package:chewie/chewie.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import '../../config/api_config.dart';
import '../../services/feed_service.dart';
import 'voice_note_player.dart';

/// Tencent links already open from anywhere, so they skip our media proxy.
String messageFileUrl(DirectMessageAttachment attachment) {
  final url = attachment.url.trim();
  final host = Uri.tryParse(url)?.host ?? '';
  return host.endsWith('.my-imcloud.com') ? url : ApiConfig.assetUrl(url);
}

/// The name to save under: the original one, made safe for a file system.
String messageFileName(DirectMessageAttachment attachment) {
  final name = attachment.name
      .split(RegExp(r'[/\\]'))
      .last
      .replaceAll(RegExp(r'[\x00-\x1f:*?"<>|]'), '_')
      .trim();
  final linkName = Uri.tryParse(attachment.url)?.pathSegments.lastOrNull ?? '';
  final extension = RegExp(r'\.[A-Za-z0-9]{1,8}$');
  if (extension.hasMatch(name)) return name;
  final suffix = extension.stringMatch(linkName) ?? '';
  return '${name.isEmpty ? 'katsklub_file' : name}$suffix';
}

enum MessageFileResult { saved, cancelled, openedInBrowser, expired, failed }

/// Downloads message files. Progress lives here, not in the bubble, because
/// bubbles are rebuilt while the chat scrolls or new messages arrive.
class MessageFileDownloader {
  MessageFileDownloader._();

  /// Saving needs the whole file in memory, so bigger files go to the browser.
  static const int maxInMemoryBytes = 25 * 1024 * 1024;

  static final Map<String, ValueNotifier<double?>> _active =
      <String, ValueNotifier<double?>>{};
  static final ValueNotifier<int> _changes = ValueNotifier<int>(0);

  /// Notifies when any download starts or ends.
  static Listenable get changes => _changes;

  /// Progress from 0 to 1 (null while unknown), or null when not downloading.
  static ValueNotifier<double?>? progressOf(DirectMessageAttachment a) =>
      _active[a.url];

  /// Returns null when this file is already being downloaded.
  static Future<MessageFileResult?> download(
    DirectMessageAttachment attachment,
  ) async {
    if (_active.containsKey(attachment.url)) return null;
    final uri = Uri.tryParse(messageFileUrl(attachment));
    if (uri == null || !uri.isScheme('https') && !uri.isScheme('http')) {
      return MessageFileResult.failed;
    }

    final progress = ValueNotifier<double?>(null);
    _active[attachment.url] = progress;
    _changes.value++;
    final client = http.Client();
    try {
      if (attachment.size > maxInMemoryBytes) return await _openInBrowser(uri);

      final response = await client
          .send(http.Request('GET', uri))
          .timeout(const Duration(seconds: 20));
      if (const {401, 403, 404, 410}.contains(response.statusCode)) {
        return MessageFileResult.expired;
      }
      if (response.statusCode != 200) return MessageFileResult.failed;

      final total = response.contentLength ?? 0;
      if (total > maxInMemoryBytes) return await _openInBrowser(uri);

      final bytes = BytesBuilder(copy: false);
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 30))) {
        bytes.add(chunk);
        if (bytes.length > maxInMemoryBytes) return await _openInBrowser(uri);
        if (total > 0) progress.value = (bytes.length / total).clamp(0.0, 1.0);
      }
      if (bytes.isEmpty) return MessageFileResult.failed;

      final savedPath = await FilePicker.saveFile(
        dialogTitle: 'Save file',
        fileName: messageFileName(attachment),
        bytes: bytes.takeBytes(),
      );
      return (savedPath ?? '').isEmpty
          ? MessageFileResult.cancelled
          : MessageFileResult.saved;
    } catch (e) {
      debugPrint('[MessageFile] download failed: $e');
      return MessageFileResult.failed;
    } finally {
      client.close();
      _active.remove(attachment.url);
      _changes.value++;
    }
  }

  static Future<MessageFileResult> _openInBrowser(Uri uri) async =>
      await launchUrl(uri, mode: LaunchMode.externalApplication)
          ? MessageFileResult.openedInBrowser
          : MessageFileResult.failed;
}

/// Downloads the file and tells the user how it went.
Future<void> saveMessageFile(
  BuildContext context,
  DirectMessageAttachment attachment,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final result = await MessageFileDownloader.download(attachment);
  final text = switch (result) {
    MessageFileResult.saved => 'File saved.',
    MessageFileResult.expired =>
      'This file has expired or is no longer available.',
    MessageFileResult.failed =>
      'Could not download the file. Please try again.',
    _ => null,
  };
  if (text == null || messenger == null || !messenger.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
    );
}

/// Shows a download icon, or the progress while the file is downloading.
class MessageFileDownloadIcon extends StatelessWidget {
  const MessageFileDownloadIcon({
    super.key,
    required this.attachment,
    required this.color,
    this.size = 20,
  });

  final DirectMessageAttachment attachment;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: ListenableBuilder(
        listenable: MessageFileDownloader.changes,
        builder: (context, _) {
          final progress = MessageFileDownloader.progressOf(attachment);
          if (progress == null) {
            return Icon(Icons.download_rounded, color: color, size: size);
          }
          return ValueListenableBuilder<double?>(
            valueListenable: progress,
            builder: (context, value, _) => CircularProgressIndicator(
              value: value,
              strokeWidth: 2,
              color: color,
            ),
          );
        },
      ),
    );
  }
}

/// Plays a video from a chat, full screen.
class MessageVideoViewer extends StatefulWidget {
  const MessageVideoViewer({super.key, required this.attachment});

  final DirectMessageAttachment attachment;

  static Future<void> open(
    BuildContext context,
    DirectMessageAttachment attachment,
  ) {
    GlobalVoicePlayerManager.stopAll();
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MessageVideoViewer(attachment: attachment),
      ),
    );
  }

  @override
  State<MessageVideoViewer> createState() => _MessageVideoViewerState();
}

class _MessageVideoViewerState extends State<MessageVideoViewer> {
  VideoPlayerController? _video;
  ChewieController? _chewie;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final video = VideoPlayerController.networkUrl(
      Uri.parse(messageFileUrl(widget.attachment)),
    );
    _video = video;
    try {
      await video.initialize();
      if (!mounted) return;
      setState(() {
        _chewie = ChewieController(
          videoPlayerController: video,
          autoPlay: true,
          aspectRatio:
              video.value.aspectRatio > 0 ? video.value.aspectRatio : 16 / 9,
        );
      });
    } catch (e) {
      debugPrint('[MessageVideo] could not play: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  void _retry() {
    _video?.dispose();
    setState(() => _failed = false);
    _load();
  }

  @override
  void dispose() {
    _chewie?.dispose();
    _video?.dispose();
    super.dispose();
  }

  Widget _buildBody() {
    if (_failed) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: Colors.white70, size: 42),
          const SizedBox(height: 10),
          const Text(
            'This video could not be played.\nIt may have expired.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
          TextButton(onPressed: _retry, child: const Text('Try again')),
        ],
      );
    }
    final chewie = _chewie;
    return chewie == null
        ? const CircularProgressIndicator(color: Colors.white70)
        : Chewie(controller: chewie);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Save video',
            onPressed: () => saveMessageFile(context, widget.attachment),
            icon: MessageFileDownloadIcon(
              attachment: widget.attachment,
              color: Colors.white,
              size: 24,
            ),
          ),
        ],
      ),
      body: SafeArea(child: Center(child: _buildBody())),
    );
  }
}
