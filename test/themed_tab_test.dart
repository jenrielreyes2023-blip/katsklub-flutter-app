import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/widgets/remote_themed_icon.dart';

const _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="M2 2h20v20z"/></svg>';
const _backdrop = 'https://example.com/bg.webp';

double _decorationOpacity(WidgetTester tester, String url) {
  final image = find.byWidgetPredicate(
    (w) => w is CachedNetworkImage && w.imageUrl == url,
  );
  return tester
      .widget<AnimatedOpacity>(
        find.ancestor(of: image, matching: find.byType(AnimatedOpacity)).first,
      )
      .opacity;
}

void main() {
  testWidgets('the decoration shows only behind the active tab',
      (tester) async {
    Future<void> show(bool selected) => tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: RemoteThemedSvgIcon(
                fallbackSvg: _svg,
                color: Colors.grey,
                remoteUrl: 'https://example.com/home.webp',
                activeBackdropUrl: _backdrop,
                isSelected: selected,
              ),
            ),
          ),
        );

    await show(false);
    expect(_decorationOpacity(tester, _backdrop), 0);
    await show(true);
    expect(_decorationOpacity(tester, _backdrop), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('themes without a decoration keep the plain icon',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(
          child: RemoteThemedSvgIcon(
            fallbackSvg: _svg,
            color: Colors.grey,
            remoteUrl: 'https://example.com/home.webp',
          ),
        ),
      ),
    );
    expect(find.byType(ThemedActiveTab), findsNothing);
  });

  testWidgets('themed tabs fit in the bottom bar with every tab active',
      (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    for (var active = 0; active < 5; active++) {
      Widget tab(int i, bool selected) => i == 4
          ? ThemedActiveTab(
              backdropUrl: _backdrop,
              frameUrl: 'https://example.com/frame.webp',
              isSelected: selected,
              child: const SizedBox.square(dimension: 32),
            )
          : RemoteThemedSvgIcon(
              fallbackSvg: _svg,
              color: Colors.grey,
              remoteUrl: 'https://example.com/$i.webp',
              activeBackdropUrl: _backdrop,
              isSelected: selected,
            );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: BottomNavigationBar(
              currentIndex: active,
              type: BottomNavigationBarType.fixed,
              selectedFontSize: 10.5,
              unselectedFontSize: 10.5,
              items: [
                for (var i = 0; i < 5; i++)
                  BottomNavigationBarItem(
                    icon: tab(i, false),
                    activeIcon: tab(i, true),
                    label: 'Tab $i',
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(BottomNavigationBar)).height,
        lessThanOrEqualTo(64),
      );
    }
  });

  testWidgets('an icon without a themed image shows its fallback widget',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RemoteThemedIcon(
          fallback: Icon(Icons.photo_camera_outlined),
        ),
      ),
    );
    expect(find.byIcon(Icons.photo_camera_outlined), findsOneWidget);
  });
}
