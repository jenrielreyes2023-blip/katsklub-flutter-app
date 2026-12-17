import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';

import '../../config/api_config.dart';
import '../../models/user.dart';
import '../../services/feed_service.dart';
import '../../widgets/smooth_bottom_sheet.dart';

void showGroupMembersSheet(BuildContext context, MessageThread thread) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final textColor = isDark ? Colors.white : const Color(0xFF111827);

  KatsBottomSheet.showCustom<void>(
    context,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Members (${thread.members.length})',
            style: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: textColor,
              fontSize: 14.sp,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 360),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: thread.members.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB),
            ),
            itemBuilder: (_, i) {
              final m = thread.members[i];
              final avatarUrl = m.avatarUrl?.trim() ?? '';
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFE5E7EB),
                  backgroundImage: avatarUrl.isNotEmpty
                      ? NetworkImage(ApiConfig.assetUrl(avatarUrl))
                      : null,
                  child: avatarUrl.isEmpty
                      ? Text(
                          m.initials,
                          style: const TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            fontWeight: FontWeight.w800,
                          ),
                        )
                      : null,
                ),
                title: Text(
                  m.displayName,
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: textColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: m.handle != null ? Text(m.handle!) : null,
              );
            },
          ),
        ),
      ],
    ),
  );
}

class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen();

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final FeedService _feedService = FeedService();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final List<User> _selected = <User>[];
  List<User> _results = const <User>[];
  bool _searching = false;
  bool _submitting = false;
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _nameController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const <User>[];
        _searching = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _searching = true);
      try {
        final results = await _feedService.searchUsers(query);
        if (!mounted) return;
        setState(() {
          _results = results;
          _searching = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _searching = false);
      }
    });
  }

  void _toggle(User user) {
    final username = user.username;
    if (username == null || username.isEmpty) return;
    setState(() {
      final i = _selected.indexWhere((u) => u.username == username);
      if (i >= 0) {
        _selected.removeAt(i);
      } else {
        _selected.add(user);
      }
    });
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a group name')),
      );
      return;
    }
    if (_selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one member')),
      );
      return;
    }
    setState(() => _submitting = true);
    try {
      final usernames = _selected
          .map((u) => u.username ?? '')
          .where((u) => u.isNotEmpty)
          .toList();
      final thread = await _feedService.createGroupThread(
        name: name,
        usernames: usernames,
      );
      if (!mounted) return;
      if (thread != null) {
        Navigator.of(context).pop(thread);
      } else {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not create group.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827);
    final inputBg = isDark ? const Color(0xFF242526) : Colors.white;

    return Scaffold(
      backgroundColor: isDark ? Theme.of(context).scaffoldBackgroundColor : const Color(0xFFF7F7F7),
      appBar: AppBar(
        backgroundColor: isDark ? Theme.of(context).colorScheme.surface : const Color(0xFFF7F7F7),
        elevation: 0,
        title: Text('New group',
            style: TextStyle(fontFamily: 'SF Pro Rounded',
                color: primaryTextColor, fontWeight: FontWeight.w800)),
        iconTheme: IconThemeData(color: isDark ? const Color(0xFFFF7A45) : const Color(0xFF111827)),
        actions: [
          TextButton(
            onPressed: _submitting ? null : _submit,
            child: Text(
              _submitting ? 'Creating…' : 'Create',
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                color: isDark ? const Color(0xFFFF7A45) : const Color(0xFF111827),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              style: TextStyle(fontFamily: 'SF Pro Rounded',color: primaryTextColor),
              decoration: InputDecoration(
                hintText: 'Group name',
                hintStyle: TextStyle(fontFamily: 'SF Pro Rounded',color: Color(0xFF9CA3AF)),
                filled: true,
                fillColor: inputBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_selected.isNotEmpty)
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _selected.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final u = _selected[i];
                    return Chip(
                      label: Text('@${u.username ?? ''}'),
                      onDeleted: () => _toggle(u),
                    );
                  },
                ),
              ),
            if (_selected.isNotEmpty) const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              style: TextStyle(fontFamily: 'SF Pro Rounded',color: primaryTextColor),
              decoration: InputDecoration(
                hintText: 'Search users by name or @username',
                hintStyle: TextStyle(fontFamily: 'SF Pro Rounded',color: Color(0xFF9CA3AF)),
                prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF9CA3AF)),
                filled: true,
                fillColor: inputBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _searching
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFFF7A45)))
                  : _results.isEmpty
                      ? const Center(
                          child: Text(
                            'Type to search for members',
                            style: TextStyle(fontFamily: 'SF Pro Rounded',color: Color(0xFF6B7280)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB)),
                          itemBuilder: (_, i) {
                            final u = _results[i];
                            final picked = _selected
                                .any((s) => s.username == u.username);
                            final avatarUrl = u.avatarUrl?.trim() ?? '';
                            return ListTile(
                              tileColor: isDark ? Theme.of(context).colorScheme.surface : Colors.white,
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFE5E7EB),
                                backgroundImage: avatarUrl.isNotEmpty
                                    ? NetworkImage(
                                        ApiConfig.assetUrl(avatarUrl))
                                    : null,
                                child: avatarUrl.isEmpty
                                    ? Text(u.initials,
                                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                                            fontWeight: FontWeight.w800,
                                            color: Colors.black))
                                    : null,
                              ),
                              title: Text(u.displayName,
                                  style: TextStyle(fontFamily: 'SF Pro Rounded',
                                      fontWeight: FontWeight.w700,
                                      color: primaryTextColor)),
                              subtitle: u.handle != null
                                  ? Text(u.handle!,
                                      style: TextStyle(fontFamily: 'SF Pro Rounded',
                                          color: isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280)))
                                  : null,
                              trailing: Icon(
                                picked
                                    ? Icons.check_circle_rounded
                                    : Icons.add_circle_outline_rounded,
                                color: picked
                                    ? const Color(0xFFFF7A45)
                                    : (isDark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280)),
                              ),
                              onTap: () => _toggle(u),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class AddMembersScreen extends StatefulWidget {
  const AddMembersScreen({required this.thread});

  final MessageThread thread;

  @override
  State<AddMembersScreen> createState() => _AddMembersScreenState();
}

class _AddMembersScreenState extends State<AddMembersScreen> {
  final FeedService _feedService = FeedService();
  final TextEditingController _searchController = TextEditingController();
  final List<User> _selected = <User>[];
  List<User> _results = const <User>[];
  bool _searching = false;
  bool _submitting = false;
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  bool _isExistingMember(User u) {
    final username = u.username ?? '';
    if (username.isEmpty) return false;
    return widget.thread.members.any((m) => m.username == username);
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final query = value.trim();
    if (query.isEmpty) {
      setState(() {
        _results = const <User>[];
        _searching = false;
      });
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _searching = true);
      try {
        final results = await _feedService.searchUsers(query);
        if (!mounted) return;
        setState(() {
          _results = results;
          _searching = false;
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _searching = false);
      }
    });
  }

  void _toggle(User user) {
    final username = user.username;
    if (username == null || username.isEmpty) return;
    if (_isExistingMember(user)) return;
    setState(() {
      final i = _selected.indexWhere((u) => u.username == username);
      if (i >= 0) {
        _selected.removeAt(i);
      } else {
        _selected.add(user);
      }
    });
  }

  Future<void> _submit() async {
    if (_selected.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _submitting = true);
    try {
      final usernames = _selected
          .map((u) => u.username ?? '')
          .where((u) => u.isNotEmpty)
          .toList();
      final updated = await _feedService.addMembersToGroup(
        threadId: widget.thread.id,
        usernames: usernames,
      );
      if (!mounted) return;
      if (updated != null) {
        Navigator.of(context).pop(updated);
      } else {
        setState(() => _submitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not add members.')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryTextColor = isDark ? Theme.of(context).colorScheme.onSurface : const Color(0xFF111827);
    final inputBg = isDark ? const Color(0xFF242526) : Colors.white;

    return Scaffold(
      backgroundColor: isDark ? Theme.of(context).scaffoldBackgroundColor : const Color(0xFFF7F7F7),
      appBar: AppBar(
        backgroundColor: isDark ? Theme.of(context).colorScheme.surface : const Color(0xFFF7F7F7),
        elevation: 0,
        title: Text('Add members',
            style: TextStyle(fontFamily: 'SF Pro Rounded',
                color: primaryTextColor, fontWeight: FontWeight.w800)),
        iconTheme: IconThemeData(color: isDark ? const Color(0xFFFF7A45) : const Color(0xFF111827)),
        actions: [
          TextButton(
            onPressed: _submitting || _selected.isEmpty ? null : _submit,
            child: Text(
              _submitting ? 'Adding…' : 'Add',
              style: TextStyle(fontFamily: 'SF Pro Rounded',
                color: _selected.isEmpty
                    ? const Color(0xFF9CA3AF)
                    : (isDark ? const Color(0xFFFF7A45) : const Color(0xFF111827)),
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_selected.isNotEmpty)
              SizedBox(
                height: 38,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _selected.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (_, i) {
                    final u = _selected[i];
                    return Chip(
                      label: Text('@${u.username ?? ''}'),
                      onDeleted: () => _toggle(u),
                    );
                  },
                ),
              ),
            if (_selected.isNotEmpty) const SizedBox(height: 8),
            TextField(
              controller: _searchController,
              onChanged: _onSearchChanged,
              style: TextStyle(fontFamily: 'SF Pro Rounded',color: primaryTextColor),
              decoration: InputDecoration(
                hintText: 'Search users by name or @username',
                hintStyle: TextStyle(fontFamily: 'SF Pro Rounded',color: Color(0xFF9CA3AF)),
                prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF9CA3AF)),
                filled: true,
                fillColor: inputBg,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _searching
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFFFF7A45)))
                  : _results.isEmpty
                      ? const Center(
                          child: Text(
                            'Type to search for users',
                            style: TextStyle(fontFamily: 'SF Pro Rounded',color: Color(0xFF6B7280)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _results.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: isDark ? const Color(0xFF2F3031) : const Color(0xFFE5E7EB)),
                          itemBuilder: (_, i) {
                            final u = _results[i];
                            final already = _isExistingMember(u);
                            final picked = _selected
                                .any((s) => s.username == u.username);
                            final avatarUrl = u.avatarUrl?.trim() ?? '';
                            return ListTile(
                              tileColor: isDark ? Theme.of(context).colorScheme.surface : Colors.white,
                              enabled: !already,
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFE5E7EB),
                                backgroundImage: avatarUrl.isNotEmpty
                                    ? NetworkImage(
                                        ApiConfig.assetUrl(avatarUrl))
                                    : null,
                                child: avatarUrl.isEmpty
                                    ? Text(u.initials,
                                        style: TextStyle(fontFamily: 'SF Pro Rounded',
                                            fontWeight: FontWeight.w800,
                                            color: Colors.black))
                                    : null,
                              ),
                              title: Text(u.displayName,
                                  style: TextStyle(fontFamily: 'SF Pro Rounded',
                                      fontWeight: FontWeight.w700,
                                      color: already ? const Color(0xFF9CA3AF) : primaryTextColor)),
                              subtitle: Text(
                                already
                                    ? 'Already in group'
                                    : (u.handle ?? ''),
                                style: TextStyle(fontFamily: 'SF Pro Rounded',
                                    color: already
                                        ? const Color(0xFF9CA3AF)
                                        : (isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280))),
                              ),
                              trailing: Icon(
                                already
                                    ? Icons.check_rounded
                                    : (picked
                                        ? Icons.check_circle_rounded
                                        : Icons.add_circle_outline_rounded),
                                color: already
                                    ? const Color(0xFF9CA3AF)
                                    : (picked
                                        ? const Color(0xFFFF7A45)
                                        : (isDark ? const Color(0xFFB0B3B8) : const Color(0xFF6B7280))),
                              ),
                              onTap: already ? null : () => _toggle(u),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
