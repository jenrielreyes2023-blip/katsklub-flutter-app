import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../config/api_config.dart';
import '../services/auth_service.dart';
import '../services/dynamic_bubble_skin_store.dart';

class CreateBubbleSkinSheet extends StatefulWidget {
  const CreateBubbleSkinSheet({
    super.key,
    required this.onPublished,
    this.initialSkin,
  });

  final VoidCallback onPublished;
  final DynamicBubbleSkin? initialSkin;

  static Future<void> show(
    BuildContext context, {
    required VoidCallback onPublished,
    DynamicBubbleSkin? initialSkin,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CreateBubbleSkinSheet(
        onPublished: onPublished,
        initialSkin: initialSkin,
      ),
    );
  }

  @override
  State<CreateBubbleSkinSheet> createState() => _CreateBubbleSkinSheetState();
}

class _CreateBubbleSkinSheetState extends State<CreateBubbleSkinSheet> {
  final _nameController = TextEditingController();
  final _keyController = TextEditingController();
  final _descController = TextEditingController();
  final _badgeController = TextEditingController(text: 'NEW SKIN');
  final _priceController = TextEditingController(text: '0');

  bool _keyManuallyEdited = false;
  bool _isImageMode = false;
  bool _isLightText = true;
  bool _isSaving = false;
  bool _isUploadingAsset = false;

  int _selectedPaletteIdx = 0;
  String _bubbleImageUrl = '';
  String _topRightUrl = '';
  String _bottomLeftUrl = '';
  String _topLeftUrl = '';
  String _bottomRightUrl = '';

  static const List<({String label, List<Color> colors})> _palettes = [
    (label: 'Sakura', colors: [Color(0xFFF472B6), Color(0xFFEC4899)]),
    (label: 'Aurora', colors: [Color(0xFF06B6D4), Color(0xFF8B5CF6)]),
    (label: 'Peach', colors: [Color(0xFFFB7185), Color(0xFFF59E0B)]),
    (label: 'Mint', colors: [Color(0xFF34D399), Color(0xFF0D9488)]),
    (label: 'Royal', colors: [Color(0xFF6366F1), Color(0xFF9333EA)]),
    (label: 'Obsidian', colors: [Color(0xFF1F2937), Color(0xFF0F172A)]),
  ];

  @override
  void initState() {
    super.initState();
    final existing = widget.initialSkin;
    if (existing != null) {
      _nameController.text = existing.name;
      _keyController.text = existing.key;
      _keyManuallyEdited = true;
      _descController.text = existing.description;
      _badgeController.text = existing.badgeText;
      _priceController.text = existing.price.toStringAsFixed(0);
      _isImageMode = existing.isImageSkin;
      _isLightText = existing.textColor.computeLuminance() > 0.45;
      _bubbleImageUrl = existing.bubbleImageUrl;
      _topRightUrl = existing.topRightUrl;
      _bottomLeftUrl = existing.bottomLeftUrl;
      _topLeftUrl = existing.topLeftUrl;
      _bottomRightUrl = existing.bottomRightUrl;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _keyController.dispose();
    _descController.dispose();
    _badgeController.dispose();
    _priceController.dispose();
    super.dispose();
  }

  String _slugify(String raw) {
    return raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
  }

  Future<String?> _pickAndUploadAsset(String label) async {
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
      );
      if (picked == null) return null;

      setState(() => _isUploadingAsset = true);
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) {
        throw StateError('Please sign in again.');
      }

      final req = http.MultipartRequest(
        'POST',
        ApiConfig.uri('/api/admin/bubble-skins/upload-asset'),
      );
      req.headers['Authorization'] = 'Bearer $token';
      req.files.add(
        await http.MultipartFile.fromPath('file', File(picked.path).path),
      );

      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final body = await streamed.stream.bytesToString();
      final decoded = jsonDecode(body);
      if (streamed.statusCode >= 200 &&
          streamed.statusCode < 300 &&
          decoded is Map &&
          decoded['ok'] == true &&
          decoded['url'] != null) {
        return decoded['url'].toString();
      }
      final errMsg = decoded is Map ? decoded['error']?.toString() : null;
      throw StateError(errMsg ?? 'Upload failed for $label');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))),
        );
      }
      return null;
    } finally {
      if (mounted) setState(() => _isUploadingAsset = false);
    }
  }

  DynamicBubbleSkin _buildPreviewSkin() {
    final colors = _palettes[_selectedPaletteIdx].colors;
    final textColor = _isLightText ? Colors.white : const Color(0xFF1F2937);
    return DynamicBubbleSkin(
      id: widget.initialSkin?.id ?? 0,
      key: _slugify(_keyController.text.isNotEmpty
          ? _keyController.text
          : _nameController.text),
      name: _nameController.text.trim().isNotEmpty
          ? _nameController.text.trim()
          : 'New Bubble Skin',
      description: _descController.text.trim(),
      badgeText: _badgeController.text.trim().isNotEmpty
          ? _badgeController.text.trim()
          : 'NEW SKIN',
      skinType: _isImageMode ? 'image' : 'gradient',
      bubbleColor: colors.first,
      gradientColors: colors,
      textColor: textColor,
      bubbleImageUrl: _bubbleImageUrl,
      topRightUrl: _topRightUrl,
      bottomLeftUrl: _bottomLeftUrl,
      topLeftUrl: _topLeftUrl,
      bottomRightUrl: _bottomRightUrl,
      price: double.tryParse(_priceController.text.trim()) ?? 0,
    );
  }

  Future<void> _publish() async {
    final name = _nameController.text.trim();
    final key = _slugify(
      _keyController.text.trim().isNotEmpty ? _keyController.text : name,
    );
    if (name.isEmpty || key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a skin name.')),
      );
      return;
    }
    if (_isImageMode && _bubbleImageUrl.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please upload a bubble background image or switch to Gradient mode.'),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final token = await AuthService().getToken();
      if (token == null || token.isEmpty) {
        throw StateError('Please sign in again.');
      }
      final skin = _buildPreviewSkin();
      final payload = <String, dynamic>{
        'key': key,
        'name': name,
        'description': _descController.text.trim().isNotEmpty
            ? _descController.text.trim()
            : 'Custom chat bubble skin available live in KatShop!',
        'badgeText': skin.badgeText,
        'skinType': _isImageMode ? 'image' : 'gradient',
        'bubbleColor': DynamicBubbleSkin.colorToHex(skin.bubbleColor),
        'gradientColors':
            skin.gradientColors.map(DynamicBubbleSkin.colorToHex).toList(),
        'textColor': DynamicBubbleSkin.colorToHex(skin.textColor),
        'bubbleImageUrl': _bubbleImageUrl,
        'topLeftUrl': _topLeftUrl,
        'topRightUrl': _topRightUrl,
        'bottomLeftUrl': _bottomLeftUrl,
        'bottomRightUrl': _bottomRightUrl,
        'price': skin.price,
        'isActive': true,
      };

      final res = await http.post(
        ApiConfig.uri('/api/admin/bubble-skins'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode(payload),
      );
      final data = jsonDecode(res.body);
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          data is! Map ||
          data['ok'] != true) {
        final err = data is Map ? data['error']?.toString() : null;
        throw StateError(err ?? 'Failed to publish bubble skin.');
      }

      await DynamicBubbleSkinStore.refresh(authToken: token, force: true);
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onPublished();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Published "$name" live to all users!'),
          backgroundColor: const Color(0xFF16A34A),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Bad state: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _buildPreviewSkin();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      margin: const EdgeInsets.only(top: 48),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Create Live Bubble Skin (OTA)',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'Appears instantly in KatShop & chats for all users without an app update.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
              const SizedBox(height: 14),

              // Live Preview Bubble
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF5F3FF),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE9D5FF)),
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: DynamicBubbleOrnamentStack(
                    skin: preview,
                    sentByMe: true,
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: preview.isImageSkin ? 16 : 14,
                        vertical: preview.isImageSkin ? 11 : 9,
                      ),
                      decoration: BoxDecoration(
                        color: preview.isImageSkin
                            ? null
                            : (preview.gradientColors.length >= 2
                                ? null
                                : preview.bubbleColor),
                        gradient: (!preview.isImageSkin &&
                                preview.gradientColors.length >= 2)
                            ? LinearGradient(colors: preview.gradientColors)
                            : null,
                        image: preview.isImageSkin
                            ? DecorationImage(
                                image: CachedNetworkImageProvider(
                                    preview.bubbleImageUrl),
                                centerSlice: preview.centerSlice,
                                fit: BoxFit.fill,
                              )
                            : null,
                        borderRadius: preview.isImageSkin
                            ? null
                            : BorderRadius.circular(16),
                      ),
                      child: Text(
                        'Live preview without app update! ✨',
                        style: TextStyle(
                          color: preview.textColor,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Mode Selector
              Row(
                children: [
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Gradient / Color')),
                      selected: !_isImageMode,
                      onSelected: (_) => setState(() => _isImageMode = false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ChoiceChip(
                      label: const Center(child: Text('Custom Image + Ornaments')),
                      selected: _isImageMode,
                      onSelected: (_) => setState(() => _isImageMode = true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Skin Name',
                  hintText: 'e.g. Sakura Blossom',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) {
                  if (!_keyManuallyEdited) {
                    _keyController.text = _slugify(v);
                  }
                  setState(() {});
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      controller: _keyController,
                      decoration: const InputDecoration(
                        labelText: 'Key ID',
                        hintText: 'sakura_blossom',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) => _keyManuallyEdited = true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _priceController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Price (KC)',
                        hintText: '0 = Free',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _badgeController,
                      decoration: const InputDecoration(
                        labelText: 'Badge',
                        hintText: 'NEW SKIN',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FilterChip(
                    label: Text(_isLightText ? 'White Text' : 'Dark Text'),
                    selected: _isLightText,
                    onSelected: (v) => setState(() => _isLightText = v),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _descController,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  hintText: 'Short description shown in KatShop',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),

              if (!_isImageMode) ...[
                const Text(
                  'Choose Gradient Palette',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: List.generate(_palettes.length, (i) {
                    final p = _palettes[i];
                    final selected = _selectedPaletteIdx == i;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedPaletteIdx = i),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: p.colors),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selected ? Colors.black : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Text(
                          p.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ] else ...[
                const Text(
                  'Upload R2 Assets (PNG / WebP / Animated WebP)',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _isUploadingAsset
                          ? null
                          : () async {
                              final url =
                                  await _pickAndUploadAsset('Bubble Background');
                              if (url != null) {
                                setState(() => _bubbleImageUrl = url);
                              }
                            },
                      icon: Icon(
                        _bubbleImageUrl.isNotEmpty
                            ? Icons.check_circle
                            : Icons.image_outlined,
                        size: 16,
                      ),
                      label: Text(_bubbleImageUrl.isNotEmpty
                          ? 'Bubble BG ✓'
                          : 'Upload Bubble BG'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isUploadingAsset
                          ? null
                          : () async {
                              final url =
                                  await _pickAndUploadAsset('Top-Right Ornament');
                              if (url != null) {
                                setState(() => _topRightUrl = url);
                              }
                            },
                      icon: Icon(
                        _topRightUrl.isNotEmpty
                            ? Icons.check_circle
                            : Icons.auto_awesome,
                        size: 16,
                      ),
                      label: Text(_topRightUrl.isNotEmpty
                          ? 'Top-Right ✓'
                          : 'Top-Right Ornament'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _isUploadingAsset
                          ? null
                          : () async {
                              final url = await _pickAndUploadAsset(
                                  'Bottom-Left Ornament');
                              if (url != null) {
                                setState(() => _bottomLeftUrl = url);
                              }
                            },
                      icon: Icon(
                        _bottomLeftUrl.isNotEmpty
                            ? Icons.check_circle
                            : Icons.auto_awesome,
                        size: 16,
                      ),
                      label: Text(_bottomLeftUrl.isNotEmpty
                          ? 'Bottom-Left ✓'
                          : 'Bottom-Left Ornament'),
                    ),
                  ],
                ),
                if (_isUploadingAsset)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: LinearProgressIndicator(),
                  ),
              ],

              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: (_isSaving || _isUploadingAsset) ? null : _publish,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _isSaving
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : const Text(
                          'Publish Live to All Users',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
