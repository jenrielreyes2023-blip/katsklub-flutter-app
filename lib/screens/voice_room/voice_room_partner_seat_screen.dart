import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../models/voice_room.dart';
import '../../services/voice_room_controller.dart';

class VoiceRoomPartnerSeatScreen extends StatefulWidget {
  const VoiceRoomPartnerSeatScreen({
    super.key,
    required this.room,
    required this.controller,
  });

  final VoiceRoom room;
  final VoiceRoomController controller;

  @override
  State<VoiceRoomPartnerSeatScreen> createState() =>
      _VoiceRoomPartnerSeatScreenState();
}

class _VoiceRoomPartnerSeatScreenState
    extends State<VoiceRoomPartnerSeatScreen> {
  static const Color _textPrimary = Color(0xFF1F2329);
  static const Color _hairline = Color(0xFFF2F3F5);
  static const Color _toggleActive = Color(0xFF2CC5F8);

  bool _saving = false;

  VoiceRoom get _liveRoom {
    final cur = widget.controller.currentRoom;
    if (cur != null && cur.id == widget.room.id) return cur;
    return widget.room;
  }

  Future<void> _updateSetting({
    bool? partnerSeatForOwner,
    bool? normalPartnerSeat,
  }) async {
    if (_saving) return;
    HapticFeedback.selectionClick();
    setState(() => _saving = true);
    final ok = await widget.controller.updateRoomInfo(
      partnerSeatForOwner: partnerSeatForOwner,
      normalPartnerSeat: normalPartnerSeat,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Failed to save Partner Seat setting'),
          duration: Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildToggleRow({
    required String label,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      color: Colors.white,
      padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 11.h),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: _textPrimary,
                fontSize: 13.5.sp,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.85,
            alignment: Alignment.centerRight,
            child: CupertinoSwitch(
              value: value,
              activeTrackColor: _toggleActive,
              inactiveTrackColor: const Color(0xFFE5E7EB),
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final room = _liveRoom;

        return Scaffold(
          backgroundColor: Colors.white,
          appBar: AppBar(
            backgroundColor: Colors.white,
            elevation: 0,
            scrolledUnderElevation: 0,
            toolbarHeight: 46.h,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: _textPrimary,
                size: 16.sp,
              ),
              onPressed: () {
                HapticFeedback.lightImpact();
                Navigator.of(context).pop();
              },
            ),
            title: Text(
              'Partner Seat',
              style: TextStyle(
                color: _textPrimary,
                fontSize: 15.sp,
                fontWeight: FontWeight.w500,
              ),
            ),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(0.8),
              child: Container(height: 0.8, color: _hairline),
            ),
          ),
          body: Column(
            children: [
              _buildToggleRow(
                label: 'Partner Seat For Owner',
                value: room.partnerSeatForOwner,
                onChanged: (val) => _updateSetting(partnerSeatForOwner: val),
              ),
              Padding(
                padding: EdgeInsets.only(left: 16.w),
                child: const Divider(
                  height: 0.8,
                  thickness: 0.8,
                  color: _hairline,
                ),
              ),
              _buildToggleRow(
                label: 'Normal Partner Seat',
                value: room.normalPartnerSeat,
                onChanged: (val) => _updateSetting(normalPartnerSeat: val),
              ),
              Padding(
                padding: EdgeInsets.only(left: 16.w),
                child: const Divider(
                  height: 0.8,
                  thickness: 0.8,
                  color: _hairline,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
