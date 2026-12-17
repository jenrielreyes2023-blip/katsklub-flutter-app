import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:http/http.dart' as http;
import 'package:mime/mime.dart';

import '../../config/api_config.dart';
import '../../services/feed_service.dart';

class MessagePhotoViewer extends StatefulWidget {
  const MessagePhotoViewer({
    required this.attachments,
    required this.initialIndex,
  });

  final List<DirectMessageAttachment> attachments;
  final int initialIndex;

  @override
  State<MessagePhotoViewer> createState() => _MessagePhotoViewerState();
}

class _MessagePhotoViewerState extends State<MessagePhotoViewer> {
  static const MethodChannel _mediaSaveChannel =
      MethodChannel('com.katsklub.app/media_save');

  late final PageController _controller;
  late int _index;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex;
    _controller = PageController(initialPage: widget.initialIndex);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _saveCurrentImage() async {
    if (_saving || _index < 0 || _index >= widget.attachments.length) return;
    final attachment = widget.attachments[_index];
    final imageUrl = ApiConfig.assetUrl(attachment.url);
    if (imageUrl.isEmpty) {
      _showViewerSnackBar('Unable to save image.');
      return;
    }

    setState(() => _saving = true);
    try {
      final bytes = await _loadImageBytes(imageUrl);
      if (bytes.isEmpty) {
        throw Exception('Empty image data');
      }

      final fileInfo = _buildSaveFileInfo(attachment, imageUrl, bytes);
      if (!kIsWeb && Platform.isAndroid) {
        try {
          final saved = await _mediaSaveChannel.invokeMethod<bool>(
            'saveImageToGallery',
            {
              'bytes': bytes,
              'fileName': fileInfo.fileName,
              'mimeType': fileInfo.mimeType,
            },
          );
          if (!mounted) return;
          if (saved == true) {
            _showViewerSnackBar('Saved to gallery.');
            return;
          }
        } on MissingPluginException {
          // Fall back to system save dialog if native channel is unavailable.
        } on PlatformException {
          // Fall back to system save dialog on legacy storage restrictions.
        }
      }

      final savedPath = await FilePicker.saveFile(
        dialogTitle: 'Save image',
        fileName: fileInfo.fileName,
        type: FileType.image,
        bytes: bytes,
      );
      if (!mounted) return;
      if (kIsWeb || (savedPath != null && savedPath.trim().isNotEmpty)) {
        _showViewerSnackBar('Image saved.');
      }
    } catch (_) {
      if (mounted) {
        _showViewerSnackBar('Failed to save image.');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<Uint8List> _loadImageBytes(String imageUrl) async {
    if (imageUrl.startsWith('data:')) {
      return UriData.parse(imageUrl).contentAsBytes();
    }
    if (!kIsWeb) {
      try {
        final cachedFile = await DefaultCacheManager().getSingleFile(imageUrl);
        final cachedBytes = await cachedFile.readAsBytes();
        if (cachedBytes.isNotEmpty) {
          return cachedBytes;
        }
      } catch (_) {}
    }
    final response = await http
        .get(Uri.parse(imageUrl))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }
    return response.bodyBytes;
  }

  ({String fileName, String mimeType}) _buildSaveFileInfo(
    DirectMessageAttachment attachment,
    String imageUrl,
    Uint8List bytes,
  ) {
    final header = bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
    final detectedMime = lookupMimeType('', headerBytes: header);
    final ext = _extensionFromMime(detectedMime) ??
        _extensionFromMime(attachment.mime) ??
        _extensionFromPath(attachment.name) ??
        _extensionFromPath(Uri.tryParse(imageUrl)?.path ?? '') ??
        'jpg';
    final mimeType = _mimeFromExtension(ext);

    final rawName = attachment.name.trim().split(RegExp(r'[/\\]')).last;
    final dotIndex = rawName.lastIndexOf('.');
    final rawBase = dotIndex > 0 ? rawName.substring(0, dotIndex) : rawName;
    final sanitizedBase = rawBase
        .replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_')
        .replaceAll(RegExp(r'^[._]+|[._]+$'), '');
    final baseName = sanitizedBase.isNotEmpty
        ? sanitizedBase
        : 'katsklub_${DateTime.now().millisecondsSinceEpoch}';
    return (fileName: '$baseName.$ext', mimeType: mimeType);
  }

  String _mimeFromExtension(String ext) {
    switch (ext) {
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'gif':
        return 'image/gif';
      case 'heic':
        return 'image/heic';
      case 'heif':
        return 'image/heif';
      case 'avif':
        return 'image/avif';
      case 'jpg':
      default:
        return 'image/jpeg';
    }
  }

  String? _extensionFromMime(String? mime) {
    switch (mime?.toLowerCase().trim()) {
      case 'image/jpeg':
      case 'image/jpg':
        return 'jpg';
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/gif':
        return 'gif';
      case 'image/heic':
        return 'heic';
      case 'image/heif':
        return 'heif';
      case 'image/avif':
        return 'avif';
      default:
        return null;
    }
  }

  String? _extensionFromPath(String path) {
    final dotIndex = path.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex >= path.length - 1) return null;
    final ext = path.substring(dotIndex + 1).toLowerCase().trim();
    const allowed = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'heif', 'avif'};
    if (!allowed.contains(ext)) return null;
    return ext == 'jpeg' ? 'jpg' : ext;
  }

  void _showViewerSnackBar(String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: widget.attachments.length,
              onPageChanged: (index) => setState(() => _index = index),
              itemBuilder: (context, index) {
                final attachment = widget.attachments[index];
                final imageUrl = ApiConfig.assetUrl(attachment.url);
                return Center(
                  child: InteractiveViewer(
                    minScale: 1,
                    maxScale: 4,
                    child: imageUrl.isEmpty
                        ? const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white,
                            size: 40,
                          )
                        : CachedNetworkImage(
                            imageUrl: imageUrl,
                            fit: BoxFit.contain,
                            placeholder: (_, __) => const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white70,
                              ),
                            ),
                            errorWidget: (_, __, ___) => const Icon(
                              Icons.broken_image_outlined,
                              color: Colors.white,
                              size: 40,
                            ),
                          ),
                  ),
                );
              },
            ),
            Positioned(
              top: 8,
              left: 8,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0x66000000),
                  foregroundColor: Colors.white,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                onPressed: _saving ? null : _saveCurrentImage,
                tooltip: 'Save image',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0x66000000),
                  disabledBackgroundColor: const Color(0x66000000),
                  foregroundColor: Colors.white,
                  disabledForegroundColor: Colors.white70,
                ),
                icon: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_rounded),
              ),
            ),
            if (widget.attachments.length > 1)
              Positioned(
                top: 14,
                left: 0,
                right: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x66000000),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${_index + 1}/${widget.attachments.length}',
                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                          color: Colors.white,
                          fontSize: 13.sp,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
