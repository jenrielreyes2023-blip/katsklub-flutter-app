# ==========================================================
# KatsKlub Android ProGuard / R8 Configuration
# ==========================================================

# 0. Attributes & Enums (required for reflection, annotations, JNI, stack traces)
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable
-keepclassmembers enum * { *; }

# 1. Flutter Framework, Plugins & Shorebird Engine
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-dontwarn io.flutter.**
-keep class androidx.lifecycle.** { *; }

# 2. Preserve all Native (JNI) methods & Dart JNI plugins
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class com.github.dart_lang.jni.** { *; }
-keep class com.github.dart_lang.jni_flutter.** { *; }

# 3. KatsKlub Native App Components (MainActivity, Receivers, VoiceRoomService)
-keep class com.katsklub.app.** { *; }

# 4. Tencent Cloud Chat SDK (IMSDK), TRTC, LiteAV, SuperPlayer & Live Plugins
# Official keep rules verified from tencent_cloud_chat_sdk consumer-proguard-rules.txt
# and Tencent TRTC / IMSDK Android documentation
-keep class com.tencent.** { *; }
-dontwarn com.tencent.**
-keep class com.tencent.imsdk.** { *; }
-dontwarn com.tencent.imsdk.**
-keep class com.tencent.chat.tencent_cloud_chat_sdk.** { *; }
-keep class com.qq.qcloud.tencent_im_sdk_plugin.** { *; }
-dontwarn com.qq.qcloud.tencent_im_sdk_plugin.**
-keep class com.tencent.trtc.** { *; }
-keep class com.tencent.trtcplugin.** { *; }
-dontwarn com.tencent.trtcplugin.**
-keep class com.tencent.liteav.** { *; }
-dontwarn com.tencent.liteav.**
-keep class com.tencent.rtmp.** { *; }
-dontwarn com.tencent.rtmp.**
-keep class com.tencent.live2.** { *; }
-dontwarn com.tencent.live2.**
-keep class com.tencent.live.beauty.** { *; }
-dontwarn com.tencent.live.beauty.**
-keep class com.tencent.vod.flutter.** { *; }
-dontwarn com.tencent.vod.flutter.**

# 5. ZEGO Express Engine SDK (Voice Room)
# Official keep rules from ZEGO Express Flutter/Android documentation
-keep class **.zego.** { *; }
-keep class im.zego.** { *; }
-dontwarn im.zego.**

# 6. Firebase Core, FCM Messaging & Google Play Services / Sign-In
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**
-keep class com.google.android.gms.** { *; }
-dontwarn com.google.android.gms.**
-keepclassmembers class * extends com.google.firebase.messaging.FirebaseMessagingService {
    <init>();
    void onMessageReceived(com.google.firebase.messaging.RemoteMessage);
}

# 7. WebRTC (verified from flutter_webrtc proguard-rules.pro)
-keep class com.cloudwebrtc.webrtc.** { *; }
-keep class org.webrtc.** { *; }
-dontwarn org.webrtc.**

# 8. Audio, Media, Camera, Speech & Utility Plugins
-keep class com.ryanheise.** { *; }
-dontwarn com.ryanheise.**
-keep class androidx.media.** { *; }
-keep class androidx.media3.** { *; }
-dontwarn androidx.media3.**
-keep class xyz.luan.audioplayers.** { *; }
-dontwarn xyz.luan.audioplayers.**
-keep class com.baseflow.permissionhandler.** { *; }
-dontwarn com.baseflow.permissionhandler.**
-keep class com.apparence.camerawesome.** { *; }
-dontwarn com.apparence.camerawesome.**
-keep class com.csdcorp.speech_to_text.** { *; }
-keep class com.llfbandit.record.** { *; }
-keep class com.tekartik.sqflite.** { *; }
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class com.fluttercandies.flutter_image_compress.** { *; }
