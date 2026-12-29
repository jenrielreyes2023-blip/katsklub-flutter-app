import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:provider/provider.dart';

import 'http_overrides_stub.dart' if (dart.library.io) 'http_overrides.dart';
import 'models/user.dart';
import 'screens/app_shell.dart';
import 'screens/login_screen.dart';
import 'screens/youtube_search_screen.dart';
import 'screens/youtube_player_screen.dart';
import 'services/auth_service.dart';
import 'services/conversation_theme.dart';
import 'services/feed_service.dart';
import 'services/global_audio_player_service.dart';
import 'services/pixel_buddy_settings.dart';
import 'utils/update_checker.dart';
import 'utils/app_route_observer.dart';
import 'utils/screen_scale.dart';
import 'providers/theme_provider.dart';
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'widgets/profile_effect_widget.dart';
import 'widgets/user_avatar_with_frame.dart';
import 'widgets/voice_room_mini_overlay.dart';
import 'services/voice_room_controller.dart';
import 'services/voice_room_foreground_service.dart';
import 'services/zego_voice_service.dart';

void _configureImageCache() {
  PaintingBinding.instance.imageCache.maximumSize = 1000;
  PaintingBinding.instance.imageCache.maximumSizeBytes =
      256 * 1024 * 1024; // 256MB
}

void _disableDebugPaintOverlays() {
  debugPaintSizeEnabled = false;
  debugPaintBaselinesEnabled = false;
  debugPaintLayerBordersEnabled = false;
  debugPaintPointersEnabled = false;
  debugRepaintRainbowEnabled = false;
}

@pragma('vm:entry-point')
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _disableDebugPaintOverlays();
  if (!kIsWeb) {
    try {
      await Firebase.initializeApp();
    } catch (_) {}
  }
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  _configureImageCache();
  configureHttpOverrides();
  final authService = AuthService();
  User? currentUser;
  try {
    currentUser = await authService.getCurrentUser();
  } catch (e) {
    debugPrint('Error getting current user on launch: $e');
  }

  final userFrame = currentUser?.avatarFrame?.trim();
  if (currentUser != null && userFrame != null && userFrame.isNotEmpty && userFrame != 'none') {
    equippedAdminFrameNotifier.value = userFrame;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('admin_equipped_frame', userFrame);
    } catch (_) {}
  } else {
    equippedAdminFrameNotifier.value = 'none';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('admin_equipped_frame');
    } catch (_) {}
  }

  // Restore cached dynamic profile effects and trigger background sync
  try {
    await ProfileEffectConfig.initFromLocalCache();
    unawaited(ProfileEffectConfig.syncWithBackend());
  } catch (_) {}

  // Restore the pixel name buddy toggle (defaults to on).
  try {
    await PixelBuddySettings.init();
  } catch (_) {}

  runApp(
    KatsKlubApp(
      authService: authService,
      initialUser: currentUser,
    ),
  );
}

class KatsKlubApp extends StatefulWidget {
  const KatsKlubApp({
    required this.authService,
    required this.initialUser,
    super.key,
  });

  final AuthService authService;
  final User? initialUser;

  @override
  State<KatsKlubApp> createState() => _KatsKlubAppState();
}

class _KatsKlubAppState extends State<KatsKlubApp> with WidgetsBindingObserver {
  final GlobalAudioPlayerService _audioPlayerService =
      GlobalAudioPlayerService();
  User? _currentUser;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _currentUser = widget.initialUser;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      UpdateChecker.checkForUpdates();
      if (_currentUser != null) {
        VoiceRoomController().tryRestoreActiveRoom(_currentUser!);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      // Stop Zego audio/mediaPlayer immediately when user swipes app out of Recents,
      // while preserving the 2-minute SharedPreferences session for auto-rejoin.
      ZegoVoiceService().teardownOnAppDetached();
      VoiceRoomForegroundService.stop();
    }
  }

  Future<void> _handleLogin(User user) async {
    final userFrame = user.avatarFrame?.trim();
    final effective = (userFrame != null && userFrame.isNotEmpty && userFrame != 'none')
        ? userFrame
        : 'none';
    equippedAdminFrameNotifier.value = effective;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (effective != 'none') {
        await prefs.setString('admin_equipped_frame', effective);
      } else {
        await prefs.remove('admin_equipped_frame');
      }
    } catch (_) {}

    try {
      final voiceCtrl = VoiceRoomController();
      if (voiceCtrl.currentRoom != null) {
        await voiceCtrl.leaveRoom();
      }
    } catch (_) {}

    await FeedService.ensureRealtimeSync();
    if (!mounted) return;

    setState(() {
      _currentUser = user;
    });
  }

  Future<void> _handleLogout() async {
    equippedAdminFrameNotifier.value = 'none';
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('admin_equipped_frame');
    } catch (_) {}
    try {
      await VoiceRoomController().leaveRoom();
    } catch (_) {}
    await widget.authService.logout();
    await ConversationThemeStore.clear();
    await FeedService.resetRealtimeSync();
    await FeedService.clearUserFeedCache();
    if (!mounted) return;

    setState(() {
      _currentUser = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _audioPlayerService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<GlobalAudioPlayerService>.value(
          value: _audioPlayerService,
        ),
        ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider(),
        ),
      ],
      child: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          return ScreenUtilInit(
            designSize: designSizeFor(MediaQuery.sizeOf(context)),
            minTextAdapt: true,
            splitScreenMode: true,
            fontSizeResolver: (fontSize, instance) {
              final scale = instance.scaleWidth <= 0 ? 1.0 : instance.scaleWidth;
              final scaled = fontSize * scale;
              return scaled <= 0 ? fontSize.toDouble() : scaled.toDouble();
            },
            builder: (context, child) {
              final remoteTheme = themeProvider.remoteTheme;
              return MaterialApp(
                navigatorKey: UpdateChecker.navigatorKey,
                navigatorObservers: [appRouteObserver],
                title: 'KatsKlub',
                debugShowCheckedModeBanner: false,
                themeMode: themeProvider.themeMode,
                theme: ThemeData(
                  useMaterial3: true,
                  fontFamily: 'SF Pro Rounded',
                  fontFamilyFallback: const [
                    'Apple Color Emoji',
                    'Noto Color Emoji',
                    'Segoe UI Emoji',
                    'EmojiOne Color',
                  ],
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: remoteTheme.primaryColor,
                    primary: remoteTheme.primaryColor,
                    secondary: const Color(0xFF111827),
                    surface: Colors.white,
                    onSurface: const Color(0xFF1C1E21),
                    brightness: Brightness.light,
                  ),
                  scaffoldBackgroundColor: Colors.white,
                  dialogTheme: const DialogThemeData(
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.transparent,
                    titleTextStyle: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                    contentTextStyle: TextStyle(
                      color: Color(0xFF4B5563),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  cardTheme: const CardThemeData(
                    color: Colors.white,
                    surfaceTintColor: Colors.transparent,
                  ),
                  bottomSheetTheme: const BottomSheetThemeData(
                    backgroundColor: Colors.white,
                    surfaceTintColor: Colors.transparent,
                  ),
                  textTheme: const TextTheme(
                    bodyLarge: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    bodyMedium: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    bodySmall: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    titleLarge: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                    titleMedium: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                    labelLarge: TextStyle(
                      color: Color(0xFF1C1E21),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.1,
                    ),
                  ),
                  appBarTheme: const AppBarTheme(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    systemOverlayStyle: SystemUiOverlayStyle(
                      statusBarColor: Colors.white,
                      statusBarIconBrightness: Brightness.dark,
                      statusBarBrightness: Brightness.light,
                      systemNavigationBarColor: Colors.white,
                      systemNavigationBarIconBrightness: Brightness.dark,
                    ),
                  ),
                  snackBarTheme: const SnackBarThemeData(
                    behavior: SnackBarBehavior.fixed,
                    backgroundColor: Color(0xFF111827),
                    contentTextStyle: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                darkTheme: ThemeData(
                  useMaterial3: true,
                  fontFamily: 'SF Pro Rounded',
                  fontFamilyFallback: const [
                    'Apple Color Emoji',
                    'Noto Color Emoji',
                    'Segoe UI Emoji',
                    'EmojiOne Color',
                  ],
                  colorScheme: ColorScheme.fromSeed(
                    seedColor: remoteTheme.primaryColor,
                    primary: remoteTheme.primaryColor,
                    secondary: const Color(0xFFE5E7EB),
                    surface: const Color(0xFF141517),
                    onSurface: const Color(0xFFF2F4F7),
                    brightness: Brightness.dark,
                  ),
                  scaffoldBackgroundColor: const Color(0xFF141517),
                  dialogTheme: const DialogThemeData(
                    backgroundColor: Color(0xFF242526),
                    surfaceTintColor: Colors.transparent,
                    titleTextStyle: TextStyle(
                      color: Colors.white,
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                    ),
                    contentTextStyle: TextStyle(
                      color: Color(0xFFB0B3B8),
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  cardTheme: const CardThemeData(
                    color: Color(0xFF242526),
                    surfaceTintColor: Colors.transparent,
                  ),
                  bottomSheetTheme: const BottomSheetThemeData(
                    backgroundColor: Color(0xFF242526),
                    surfaceTintColor: Colors.transparent,
                  ),
                  textTheme: const TextTheme(
                    bodyLarge: TextStyle(
                      color: Color(0xFFF2F4F7),
                      fontSize: 17,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    bodyMedium: TextStyle(
                      color: Color(0xFFF2F4F7),
                      fontSize: 15,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    bodySmall: TextStyle(
                      color: Color(0xFFF2F4F7),
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 0.2,
                    ),
                    titleLarge: TextStyle(
                      color: Color(0xFFF7F8FA),
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                    titleMedium: TextStyle(
                      color: Color(0xFFF7F8FA),
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                    labelLarge: TextStyle(
                      color: Color(0xFFF2F4F7),
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.1,
                    ),
                  ),
                  appBarTheme: const AppBarTheme(
                    backgroundColor: Color(0xFF141517),
                    foregroundColor: Color(0xFFF7F8FA),
                    surfaceTintColor: Colors.transparent,
                    elevation: 0,
                    systemOverlayStyle: SystemUiOverlayStyle(
                      statusBarColor: Color(0xFF141517),
                      statusBarIconBrightness: Brightness.light,
                      statusBarBrightness: Brightness.dark,
                      systemNavigationBarColor: Color(0xFF141517),
                      systemNavigationBarIconBrightness: Brightness.light,
                    ),
                  ),
                  snackBarTheme: const SnackBarThemeData(
                    behavior: SnackBarBehavior.fixed,
                    backgroundColor: Color(0xFF1F2937),
                    contentTextStyle: TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                builder: (context, widget) {
                  return Stack(
                    children: [
                      MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(
                            MediaQuery.of(context).textScaler.scale(1.0).clamp(0.85, 1.3),
                          ),
                        ),
                        child: widget!,
                      ),
                      const VoiceRoomMiniOverlay(),
                    ],
                  );
                },
                routes: {
                  '/youtube': (context) => const YouTubeSearchScreen(),
                  '/youtube/search': (context) => const YouTubeSearchScreen(),
                },
                onGenerateRoute: (settings) {
                  if (settings.name == '/youtube/player') {
                    final args = settings.arguments as Map<String, dynamic>?;
                    return MaterialPageRoute(
                      builder: (_) => YouTubePlayerScreen(
                        videoId: args?['videoId'] ?? '',
                        title: args?['title'],
                        author: args?['author'],
                        thumbnail: args?['thumbnail'],
                        streamUrl: args?['streamUrl'],
                      ),
                    );
                  }
                  return null;
                },
                home: child,
              );
            },
            child: _currentUser == null
                ? LoginScreen(
                    authService: widget.authService,
                    onLoginSuccess: (user) {
                      _handleLogin(user);
                    },
                  )
                : AppShell(
                    user: _currentUser!,
                    onLogout: _handleLogout,
                  ),
          );
        },
      ),
    );
  }
}
