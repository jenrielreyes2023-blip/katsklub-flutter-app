import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:katsklub_flutter/utils/screen_scale.dart';

/// Size of 100.w, 100.h, 100.r and 100.sp on a phone, scaled like in main.dart.
Future<List<double>> _sizesOn(WidgetTester tester, Size screen) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = screen;
  addTearDown(tester.view.reset);
  late List<double> sizes;
  await tester.pumpWidget(
    Builder(
      builder: (context) => ScreenUtilInit(
        designSize: designSizeFor(MediaQuery.sizeOf(context)),
        minTextAdapt: true,
        splitScreenMode: true,
        fontSizeResolver: (size, instance) => size * instance.scaleWidth,
        builder: (_, __) => Builder(
          builder: (_) {
            sizes = [100.w, 100.h, 100.r, 100.sp];
            return const SizedBox();
          },
        ),
      ),
    ),
  );
  await tester.pump();
  return sizes;
}

void main() {
  test('phones up to 393 x 873 keep the old scale', () {
    for (final s in const [Size(320, 640), Size(360, 780), Size(384, 854), Size(393, 873)]) {
      final design = designSizeFor(s);
      expect(design.width, closeTo(360, 0.001), reason: '$s');
      expect(design.height, closeTo(690, 0.001), reason: '$s');
    }
  });

  testWidgets('larger phones, tablets and landscape do not get bigger things',
      (tester) async {
    final usual = await _sizesOn(tester, const Size(393, 873));
    expect(usual[0], closeTo(109.17, 0.01));
    for (final s in const [Size(412, 915), Size(430, 932), Size(480, 1040), Size(800, 1280)]) {
      final sizes = await _sizesOn(tester, s);
      for (var i = 0; i < sizes.length; i++) {
        expect(sizes[i], closeTo(usual[i], 0.01), reason: '$s item $i');
      }
    }
    final landscape = await _sizesOn(tester, const Size(873, 393));
    expect(landscape[0], closeTo(usual[0], 0.01));
  });

  testWidgets('small phones still shrink', (tester) async {
    final small = await _sizesOn(tester, const Size(320, 640));
    expect(small[0], closeTo(88.89, 0.01));
  });

  testWidgets('chromeScaleFor keeps fixed icons proportional across phone widths',
      (tester) async {
    expect(chromeScaleFor(const Size(393, 873)), 1.0);
    expect(chromeScaleFor(const Size(412, 915)), closeTo(412 / 393, 0.0001));
    expect(chromeScaleFor(const Size(450, 980)), closeTo(450 / 393, 0.0001));
    expect(chromeScaleFor(const Size(360, 800)), closeTo(360 / 393, 0.0001));

    final w360 = (await _sizesOn(tester, const Size(360, 800)))[0];
    final w393 = (await _sizesOn(tester, const Size(393, 873)))[0];
    final w450 = (await _sizesOn(tester, const Size(450, 980)))[0];

    final ratio360 = (28 * chromeScaleFor(const Size(360, 800))) / w360;
    final ratio393 = (28 * chromeScaleFor(const Size(393, 873))) / w393;
    final ratio450 = (28 * chromeScaleFor(const Size(450, 980))) / w450;

    expect(ratio360, closeTo(ratio393, 0.0001));
    expect(ratio450, closeTo(ratio393, 0.0001));
  });
}
