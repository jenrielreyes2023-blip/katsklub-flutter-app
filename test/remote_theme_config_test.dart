import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/models/remote_theme_config.dart';

const _light = 'https://example.com/light.webp';
const _dark = 'https://example.com/dark.webp';

void main() {
  test('dark mode uses the dark header image, also after caching', () {
    final theme = RemoteThemeConfig.fromJson(const {
      'themeKey': 'christmas',
      'headerBgImageUrl': _light,
      'headerBgImageDarkUrl': _dark,
    });
    final cached = RemoteThemeConfig.fromJson(theme.toJson());
    for (final t in [theme, cached]) {
      expect(t.headerBackgroundImage(false), _light);
      expect(t.headerBackgroundImage(true), _dark);
    }
  });

  test('a theme with one header image uses it in both modes', () {
    final theme = RemoteThemeConfig.fromJson(const {
      'themeKey': 'new_year',
      'headerBgImageUrl': _light,
    });
    expect(theme.headerBackgroundImage(false), _light);
    expect(theme.headerBackgroundImage(true), _light);
  });
}
