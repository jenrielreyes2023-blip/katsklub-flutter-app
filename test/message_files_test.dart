import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/messages/chat_thread_screen.dart';
import 'package:katsklub_flutter/screens/messages/message_file_actions.dart';
import 'package:katsklub_flutter/services/feed_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _fileUrl = 'https://20047194-sg.rich.my-imcloud.com/abc123.pdf?auth=k';

class _FakePicker extends FilePickerPlatform {
  String? savedName;
  Uint8List? savedBytes;
  String? answer = '/document/1';

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    savedName = fileName;
    savedBytes = bytes;
    return answer;
  }
}

DirectMessageAttachment _file({
  String url = _fileUrl,
  String name = 'Resume (final).pdf',
  int size = 9,
}) =>
    DirectMessageAttachment(
      url: url,
      type: 'file',
      name: name,
      mime: 'application/pdf',
      size: size,
    );

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late _FakePicker picker;
  late List<Uri> requested;
  String? browserUrl;
  var status = 200;

  http.Client client() => MockClient((request) async {
        final path = request.url.path;
        if (path.endsWith('/api/messages/threads/5')) {
          Map<String, dynamic> message(int id, Map<String, dynamic> att) => {
                'id': '$id',
                'conversationId': '5',
                'body': '',
                'createdAt': '2026-12-01T00:0$id:00.000Z',
                'sender': {'id': '20', 'username': 'bob', 'fullName': 'Bob'},
                'attachments': [att],
              };
          return http.Response(
            jsonEncode({
              'ok': true,
              'thread': {
                'id': '5',
                'otherUser': {'id': '20', 'username': 'bob'},
              },
              'messages': [
                message(1, {
                  'url': _fileUrl,
                  'type': 'file',
                  'name': 'Resume (final).pdf',
                  'mime': '',
                  'size': 38912,
                }),
                message(2, {
                  'url': 'https://media.katsklub.co.uk/v.mp4',
                  'type': 'video',
                  'name': 'clip.mp4',
                  'mime': 'video/mp4',
                }),
              ],
            }),
            200,
          );
        }
        if (request.url.host.endsWith('my-imcloud.com')) {
          requested.add(request.url);
          return http.Response.bytes(utf8.encode('hello pdf'), status);
        }
        return http.Response('{}', 404);
      });

  Future<MessageFileResult?> download(DirectMessageAttachment file) =>
      http.runWithClient(() => MessageFileDownloader.download(file), client);

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({
      'katsklub_auth_token': 'token',
      'katsklub_dm_media_7day_notice_seen_v1': true,
    });
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp',
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async {
        browserUrl = (call.arguments as Map)['url'] as String?;
        return true;
      },
    );
    browserUrl = null;
    picker = _FakePicker();
    FilePickerPlatform.instance = picker;
    requested = [];
    status = 200;
    ChatThreadScreen.clearMessageCache();
  });

  test('saves the file under its original name', () async {
    expect(await download(_file()), MessageFileResult.saved);
    expect(requested, [Uri.parse(_fileUrl)]);
    expect(picker.savedName, 'Resume (final).pdf');
    expect(utf8.decode(picker.savedBytes!), 'hello pdf');
    expect(MessageFileDownloader.progressOf(_file()), isNull);
  });

  test('reports a cancelled save, an expired file and a server error',
      () async {
    picker.answer = null;
    expect(await download(_file()), MessageFileResult.cancelled);
    status = 404;
    expect(await download(_file()), MessageFileResult.expired);
    status = 500;
    expect(await download(_file()), MessageFileResult.failed);
    expect(MessageFileDownloader.progressOf(_file()), isNull);
  });

  test('a second tap does not start the same download twice', () async {
    final first = download(_file());
    expect(await download(_file()), isNull);
    expect(await first, MessageFileResult.saved);
    expect(requested, hasLength(1));
  });

  test('a big file goes to the browser instead of memory', () async {
    expect(
      await download(_file(size: MessageFileDownloader.maxInMemoryBytes + 1)),
      MessageFileResult.openedInBrowser,
    );
    expect(browserUrl, _fileUrl);
    expect(requested, isEmpty);
    expect(picker.savedBytes, isNull);
  });

  test('builds a usable file name', () {
    expect(messageFileName(_file(name: '../../etc/a:b.pdf')), 'a_b.pdf');
    expect(messageFileName(_file(name: 'Notes')), 'Notes.pdf');
    expect(messageFileName(_file(name: '')), 'katsklub_file.pdf');
  });

  testWidgets('tells the user how the download went', (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => saveMessageFile(context, _file()),
                child: const Text('save'),
              ),
            ),
          ),
        ),
      );
      Future<void> tapSave() async {
        await tester.tap(find.text('save'));
        await tester.pump();
        // The end of a stream needs real time, which widget tests fake
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await _settle(tester);
      }

      await tapSave();
      expect(find.text('File saved.'), findsOneWidget);
      status = 404;
      await tapSave();
      expect(find.textContaining('has expired'), findsOneWidget);
    }, client);
  });

  testWidgets('tapping works in a real chat, for files and videos',
      (tester) async {
    await http.runWithClient(() async {
      await tester.pumpWidget(
        ChangeNotifierProvider<ThemeProvider>(
          create: (_) => ThemeProvider(),
          child: ScreenUtilInit(
            designSize: const Size(360, 690),
            child: const MaterialApp(home: ChatThreadScreen(initialThreadId: 5)),
          ),
        ),
      );
      await _settle(tester);

      expect(find.text('38.0 KB'), findsOneWidget);
      expect(find.byIcon(Icons.download_rounded), findsOneWidget);
      await tester.tap(find.text('Resume (final).pdf'));
      await _settle(tester);
      expect(requested, [Uri.parse(_fileUrl)]);

      // The video shows as a picture with a play button, not as a file name
      expect(find.text('clip.mp4'), findsNothing);
      final pictures = tester
          .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
          .map((image) => image.imageUrl);
      expect(
        pictures,
        contains(
          endsWith(
            '/api/video-thumb?url='
            'https%3A%2F%2Fmedia.katsklub.co.uk%2Fv.mp4',
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.play_arrow_rounded));
      await _settle(tester);
      expect(find.byType(MessageVideoViewer), findsOneWidget);
      // There is no video engine in tests, so this also covers the error state
      expect(find.textContaining('could not be played'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 6));
    }, client);
  });
}
