import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/config/post_backgrounds.dart';
import 'package:katsklub_flutter/models/post.dart';
import 'package:katsklub_flutter/providers/theme_provider.dart';
import 'package:katsklub_flutter/screens/edit_post_screen.dart';
import 'package:katsklub_flutter/widgets/post_card.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PostBackgroundPreset catalog', () {
    test('defines 12 unique presets with solid, gradient, and illustrated mix', () {
      expect(kPostBackgroundPresets.length, 12);

      final ids = kPostBackgroundPresets.map((p) => p.id).toSet();
      expect(ids.length, 12);

      final solidCount = kPostBackgroundPresets
          .where((p) => p.style == PostBackgroundStyle.solid)
          .length;
      final gradientCount = kPostBackgroundPresets
          .where((p) => p.style == PostBackgroundStyle.gradient)
          .length;
      final illustratedCount = kPostBackgroundPresets
          .where((p) => p.style == PostBackgroundStyle.illustrated)
          .length;

      expect(solidCount, 4);
      expect(gradientCount, 4);
      expect(illustratedCount, 4);

      for (final preset in kPostBackgroundPresets) {
        expect(findPostBackgroundPreset(preset.id), same(preset));
        if (preset.style == PostBackgroundStyle.illustrated) {
          expect(preset.pattern, isNot(PostBackgroundPattern.none));
          expect(preset.accentEmojis, isNotEmpty);
        }
      }

      expect(findPostBackgroundPreset(null), isNull);
      expect(findPostBackgroundPreset(''), isNull);
      expect(findPostBackgroundPreset('unknown_preset'), isNull);
    });

    test('canUsePostBackground enforces 130-char limit and no media', () {
      expect(
        canUsePostBackground(text: 'a' * 130, hasMedia: false),
        isTrue,
      );
      expect(
        canUsePostBackground(text: 'a' * 131, hasMedia: false),
        isFalse,
      );
      expect(
        canUsePostBackground(text: 'Short text', hasMedia: true),
        isFalse,
      );
      expect(
        canUsePostBackground(
          text: 'Short text',
          hasMedia: false,
          isSpecialPost: true,
        ),
        isFalse,
      );
    });

    test('font size scales down as text gets longer', () {
      final shortSize = computePostBackgroundFontSize('Hi there!');
      final medSize = computePostBackgroundFontSize('a' * 50);
      final longSize = computePostBackgroundFontSize('a' * 85);
      final maxSize = computePostBackgroundFontSize('a' * 125);

      expect(shortSize, greaterThan(medSize));
      expect(medSize, greaterThan(longSize));
      expect(longSize, greaterThan(maxSize));
    });
  });

  group('Post model post_background serialization', () {
    test('fromJson parses snake_case and camelCase post_background', () {
      final snakePost = Post.fromJson(<String, dynamic>{
        'id': '1',
        'text': 'Hello colored world!',
        'post_background': 'grad_sunset',
      });
      expect(snakePost.postBackground, 'grad_sunset');
      expect(snakePost.hasPostBackground, isTrue);

      final camelPost = Post.fromJson(<String, dynamic>{
        'id': '2',
        'text': 'Hello again!',
        'postBackground': 'illus_hearts',
      });
      expect(camelPost.postBackground, 'illus_hearts');
      expect(camelPost.hasPostBackground, isTrue);
    });

    test('hasPostBackground is false when unknown preset or media attached', () {
      final unknown = Post.fromJson(<String, dynamic>{
        'id': '3',
        'text': 'Hello',
        'post_background': 'does_not_exist',
      });
      expect(unknown.hasPostBackground, isFalse);

      final withImage = Post.fromJson(<String, dynamic>{
        'id': '4',
        'text': 'Hello',
        'post_background': 'solid_coral',
        'imageUrls': ['https://media.katsklub.co.uk/test.webp'],
      });
      expect(withImage.hasPostBackground, isFalse);
    });

    test('toJson and copyWith preserve and clear postBackground', () {
      final post = Post.fromJson(<String, dynamic>{
        'id': '5',
        'text': 'Keep it colorful',
        'post_background': 'illus_stars',
      });
      final json = post.toJson();
      expect(json['post_background'], 'illus_stars');
      expect(json['postBackground'], 'illus_stars');

      final reparsed = Post.fromJson(json);
      expect(reparsed.postBackground, 'illus_stars');

      final preserved = post.copyWith(likeCount: 10);
      expect(preserved.postBackground, 'illus_stars');

      final cleared = post.copyWith(clearPostBackground: true);
      expect(cleared.postBackground, isNull);
    });
  });

  group('PostBackground widgets', () {
    testWidgets('PostBackgroundCard renders centered bold text and respects minHeight',
        (tester) async {
      final preset = findPostBackgroundPreset('illus_party')!;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: PostBackgroundCard(
                preset: preset,
                text: 'Happy Friday everyone!',
              ),
            ),
          ),
        ),
      );

      final textFinder = find.text('Happy Friday everyone!');
      expect(textFinder, findsOneWidget);
      final textWidget = tester.widget<Text>(textFinder);
      expect(textWidget.textAlign, TextAlign.center);
      expect(textWidget.style?.fontWeight, FontWeight.w800);
      expect(textWidget.style?.color, preset.textColor);

      final cardSize = tester.getSize(find.byType(PostBackgroundCard));
      expect(cardSize.height, greaterThanOrEqualTo(252.0));
    });

    testWidgets('PostBackgroundSwatchRow selects preset and plain option',
        (tester) async {
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                return PostBackgroundSwatchRow(
                  selectedId: selected,
                  onSelected: (id) => setState(() => selected = id),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.bySemanticsLabel('Coral background'));
      await tester.pump();
      expect(selected, 'solid_coral');

      await tester.tap(find.bySemanticsLabel('Plain background'));
      await tester.pump();
      expect(selected, isNull);
    });

    testWidgets('EditPostScreen previews background and clears past 130 chars',
        (tester) async {
      final post = Post.fromJson(<String, dynamic>{
        'id': '42',
        'authorFullName': 'Test User',
        'authorUsername': 'testuser',
        'text': 'Short status',
        'visibility': 'public',
      });

      await tester.pumpWidget(
        MaterialApp(
          home: EditPostScreen(post: post),
        ),
      );

      // Swatches visible for short text-only post
      expect(find.byType(PostBackgroundSwatchRow), findsOneWidget);
      expect(find.byType(PostBackgroundComposerCanvas), findsNothing);

      // Tap a preset -> composer canvas preview appears
      await tester.tap(find.bySemanticsLabel('Cobalt background'));
      await tester.pump();
      expect(find.byType(PostBackgroundComposerCanvas), findsOneWidget);

      // Typing past 130 chars clears background and hides swatches
      await tester.enterText(find.byType(TextField), 'x' * 131);
      await tester.pump();
      expect(find.byType(PostBackgroundComposerCanvas), findsNothing);
      expect(find.byType(PostBackgroundSwatchRow), findsNothing);

      // Trimming back to <= 130 re-shows swatches (background stays cleared)
      await tester.enterText(find.byType(TextField), 'Back under limit');
      await tester.pump();
      expect(find.byType(PostBackgroundSwatchRow), findsOneWidget);
      expect(find.byType(PostBackgroundComposerCanvas), findsNothing);
    });

    testWidgets('EditPostScreen hides swatches when post has media',
        (tester) async {
      final mediaPost = Post.fromJson(<String, dynamic>{
        'id': '43',
        'authorFullName': 'Test User',
        'authorUsername': 'testuser',
        'text': 'Photo caption',
        'visibility': 'public',
        'imageUrls': ['https://media.katsklub.co.uk/sample.webp'],
      });

      await tester.pumpWidget(
        MaterialApp(
          home: EditPostScreen(post: mediaPost),
        ),
      );

      expect(find.byType(PostBackgroundSwatchRow), findsNothing);
    });

    testWidgets('the background touches both screen edges in feed and editor',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final post = Post.fromJson(<String, dynamic>{
        'id': '44',
        'authorFullName': 'Test User',
        'authorUsername': 'testuser',
        'text': 'Edge to edge',
        'visibility': 'public',
        'post_background': 'grad_sunset',
      });
      Future<void> show(Widget home) => tester.pumpWidget(
            ChangeNotifierProvider<ThemeProvider>(
              create: (_) => ThemeProvider(),
              child: ScreenUtilInit(
                designSize: const Size(360, 690),
                builder: (_, __) => MaterialApp(home: home),
              ),
            ),
          );

      await show(Scaffold(body: ListView(children: [PostCard(post: post)])));
      await tester.pump(const Duration(milliseconds: 200));
      final feed = tester.getRect(find.byType(PostBackgroundCard));
      expect(feed.left, 0);
      expect(feed.right, 360);

      await show(EditPostScreen(post: post));
      await tester.pump(const Duration(milliseconds: 500));
      final canvas = tester.getRect(
        find
            .descendant(
              of: find.byType(PostBackgroundComposerCanvas),
              matching: find.byType(ClipRect),
            )
            .first,
      );
      expect(canvas.left, 0);
      expect(canvas.right, 360);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
