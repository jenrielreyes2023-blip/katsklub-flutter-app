import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../models/voice_room_music_track.dart';
import '../services/voice_room_music_service.dart';
import 'voice_room_chat_toast.dart';

/// Clean white WePlay-style dialog to create a new custom Voice Room playlist.
Future<VoiceRoomCustomPlaylist?> showCreateVoiceRoomPlaylistDialog(
  BuildContext context,
) async {
  final textController = TextEditingController();
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) {
      return AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.r)),
        title: Text(
          'Create Playlist',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: const Color(0xFF1A1A1A),
            fontSize: 15.sp,
            fontWeight: FontWeight.w700,
          ),
        ),
        content: TextField(
          controller: textController,
          autofocus: true,
          maxLength: 32,
          style: TextStyle(
            fontFamily: 'SF Pro Rounded',
            color: const Color(0xFF1A1A1A),
            fontSize: 13.5.sp,
          ),
          decoration: InputDecoration(
            hintText: 'Enter playlist name',
            hintStyle: TextStyle(
              fontFamily: 'SF Pro Rounded',
              color: const Color(0xFF9E9EA7),
              fontSize: 13.sp,
            ),
            filled: true,
            fillColor: const Color(0xFFF5F6F8),
            counterText: '',
            contentPadding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12.r),
              borderSide: BorderSide.none,
            ),
          ),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
          },
        ),
        actionsPadding: EdgeInsets.fromLTRB(16.w, 0, 16.w, 12.h),
        actions: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFF3F4F6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    padding: EdgeInsets.symmetric(vertical: 10.h),
                  ),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: const Color(0xFF6B7280),
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: TextButton(
                  onPressed: () {
                    final v = textController.text.trim();
                    if (v.isEmpty) return;
                    Navigator.pop(ctx, v);
                  },
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFF1DBBFF),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10.r),
                    ),
                    padding: EdgeInsets.symmetric(vertical: 10.h),
                  ),
                  child: Text(
                    'Create',
                    style: TextStyle(
                      fontFamily: 'SF Pro Rounded',
                      color: Colors.white,
                      fontSize: 13.sp,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
  textController.dispose();

  if (name == null || name.trim().isEmpty) return null;
  return VoiceRoomMusicService().createCustomPlaylist(name.trim());
}

/// Clean white WePlay-style bottom sheet to add a track into Favorites or any custom playlist.
Future<void> showAddToVoiceRoomPlaylistSheet(
  BuildContext context,
  VoiceRoomMusicTrack track, {
  VoidCallback? onUpdated,
}) async {
  final service = VoiceRoomMusicService();
  var playlists = await service.getCustomPlaylists();
  var favIds = await service.getFavoriteTrackIds();

  if (!context.mounted) return;

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (sheetCtx) {
      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final isFav = favIds.contains(track.id);
          final bottomSafe = MediaQuery.of(ctx).padding.bottom;

          return Container(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.55,
            ),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20.r)),
            ),
            padding: EdgeInsets.fromLTRB(
              16.w,
              10.h,
              16.w,
              bottomSafe > 0 ? bottomSafe + 10.h : 16.h,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 34.w,
                  height: 3.5.h,
                  decoration: BoxDecoration(
                    color: const Color(0xFFDADCE0),
                    borderRadius: BorderRadius.circular(999.r),
                  ),
                ),
                SizedBox(height: 12.h),
                Text(
                  'Add to Playlist',
                  style: TextStyle(
                    fontFamily: 'SF Pro Rounded',
                    color: const Color(0xFF1A1A1A),
                    fontSize: 15.sp,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 12.h),

                // Create Playlist shortcut
                GestureDetector(
                  onTap: () async {
                    HapticFeedback.lightImpact();
                    final created = await showCreateVoiceRoomPlaylistDialog(ctx);
                    if (created != null) {
                      await service.addTrackToCustomPlaylist(created.id, track);
                      playlists = await service.getCustomPlaylists();
                      onUpdated?.call();
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                        VoiceRoomChatToast.show(context, 'Added to ${created.name}');
                      }
                    }
                  },
                  child: Container(
                    width: double.infinity,
                    height: 42.h,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8FAFF),
                      borderRadius: BorderRadius.circular(12.r),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.playlist_add_rounded,
                          color: const Color(0xFF1DBBFF),
                          size: 19.r,
                        ),
                        SizedBox(width: 6.w),
                        Text(
                          'Create Playlist',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFF1DBBFF),
                            fontSize: 13.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: 10.h),

                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      // Favorites row
                      ListTile(
                        contentPadding: EdgeInsets.symmetric(horizontal: 4.w),
                        leading: Container(
                          width: 38.r,
                          height: 38.r,
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFFF9EC4), Color(0xFFFFD1E3)],
                            ),
                            borderRadius: BorderRadius.circular(10.r),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.favorite_rounded,
                            color: Colors.white,
                            size: 19.r,
                          ),
                        ),
                        title: Text(
                          'Favorites',
                          style: TextStyle(
                            fontFamily: 'SF Pro Rounded',
                            color: const Color(0xFF1A1A1A),
                            fontSize: 13.5.sp,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Icon(
                          isFav ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                          color: isFav ? const Color(0xFFFF3B7F) : const Color(0xFFC4C7CE),
                          size: 20.r,
                        ),
                        onTap: () async {
                          HapticFeedback.lightImpact();
                          if (!isFav) {
                            await service.toggleFavorite(track);
                            favIds = await service.getFavoriteTrackIds();
                            setSheetState(() {});
                            onUpdated?.call();
                          }
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            VoiceRoomChatToast.show(context, 'Saved to Favorites');
                          }
                        },
                      ),

                      // Custom playlists
                      for (final pl in playlists)
                        ListTile(
                          contentPadding: EdgeInsets.symmetric(horizontal: 4.w),
                          leading: Container(
                            width: 38.r,
                            height: 38.r,
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF56D4FF), Color(0xFFA8EAFF)],
                              ),
                              borderRadius: BorderRadius.circular(10.r),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.queue_music_rounded,
                              color: Colors.white,
                              size: 19.r,
                            ),
                          ),
                          title: Text(
                            pl.name,
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF1A1A1A),
                              fontSize: 13.5.sp,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            '${pl.tracks.length} ${pl.tracks.length == 1 ? 'song' : 'songs'}',
                            style: TextStyle(
                              fontFamily: 'SF Pro Rounded',
                              color: const Color(0xFF9E9EA7),
                              fontSize: 11.sp,
                            ),
                          ),
                          trailing: Icon(
                            pl.tracks.any((t) => t.id == track.id)
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: pl.tracks.any((t) => t.id == track.id)
                                ? const Color(0xFF1DBBFF)
                                : const Color(0xFFC4C7CE),
                            size: 20.r,
                          ),
                          onTap: () async {
                            HapticFeedback.lightImpact();
                            await service.addTrackToCustomPlaylist(pl.id, track);
                            onUpdated?.call();
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              VoiceRoomChatToast.show(context, 'Added to ${pl.name}');
                            }
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}
