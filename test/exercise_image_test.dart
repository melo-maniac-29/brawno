import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// A 1x1 GIF with two frames of 100 ms, repeating for ever.
final _animation = Uint8List.fromList([
  ...'GIF89a'.codeUnits, 1, 0, 1, 0, 0x80, 0, 0, 0, 0, 0, 255, 255, 255, //
  0x21, 0xff, 11, ...'NETSCAPE2.0'.codeUnits, 3, 1, 0, 0, 0,
  for (final pixel in [0x44, 0x4c]) ...[
    0x21, 0xf9, 4, 0, 10, 0, 0, 0, //
    0x2c, 0, 0, 0, 0, 1, 0, 1, 0, 0, 2, 2, pixel, 1, 0,
  ],
  0x3b,
]);

class _Assets extends CachingAssetBundle {
  _Assets({required this.loops});
  final bool loops;

  @override
  Future<ByteData> load(String key) async {
    if (key == 'AssetManifest.bin') return const StandardMessageCodec().encodeMessage(<String, Object>{})!;
    if (key.startsWith('assets/thumbs/') || (loops && key.startsWith('assets/loops/'))) {
      return ByteData.sublistView(_animation);
    }
    throw FlutterError('missing $key');
  }
}

void main() {
  setUp(
    () => imageCache
      ..clear()
      ..clearLiveImages(),
  );

  Widget app(Widget child, {bool loops = true, bool reduced = false}) => MaterialApp(
    theme: AppTheme.dark,
    home: DefaultAssetBundle(
      bundle: _Assets(loops: loops),
      child: MediaQuery(
        data: MediaQueryData(size: const Size(800, 600), disableAnimations: reduced),
        child: child,
      ),
    ),
  );

  final loop = find.descendant(of: find.byKey(const ValueKey('loop')), matching: find.byType(RawImage));

  /// How often the loop's picture changes over about a second.
  Future<int> changes(WidgetTester tester) async {
    var count = 0;
    Object? last;
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 100));
      if (loop.evaluate().isEmpty) continue;
      final image = tester.widget<RawImage>(loop).image;
      if (image == null) continue;
      if (last != null && !image.isCloneOf(last as dynamic)) count++;
      last = image.clone();
    }
    return count;
  }

  testWidgets('plays the loop when there is one', (tester) async {
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80))));
    expect(await changes(tester), greaterThan(2));
  });

  testWidgets('without a loop file the still stays', (tester) async {
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80)), loops: false));
    expect(await changes(tester), 0);
    expect(find.byType(RawImage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stays still when asked to or when the phone asks for less motion', (tester) async {
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80, moving: false))));
    expect(await changes(tester), 0);
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80)), reduced: true));
    expect(await changes(tester), 0);
    expect(loop, findsNothing);
  });

  testWidgets('stops while tickers are off', (tester) async {
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80))));
    await changes(tester);
    await tester.pumpWidget(
      app(const TickerMode(enabled: false, child: Center(child: ExerciseImage('a', height: 80)))),
    );
    await changes(tester);
    expect(await changes(tester), 0);
  });

  testWidgets('stops while covered by a sheet', (tester) async {
    await tester.pumpWidget(app(const Center(child: ExerciseImage('a', height: 80))));
    await changes(tester);
    showModalBottomSheet<void>(context: tester.element(find.byType(ExerciseImage)), builder: (_) => const SizedBox());
    await changes(tester);
    expect(await changes(tester), 0);
  });

  testWidgets('stops when scrolled off screen and starts again', (tester) async {
    final scroll = ScrollController();
    await tester.pumpWidget(
      app(
        SingleChildScrollView(
          controller: scroll,
          child: const Column(children: [ExerciseImage('a', height: 80), SizedBox(height: 2000)]),
        ),
      ),
    );
    expect(await changes(tester), greaterThan(2));
    scroll.jumpTo(1000);
    await changes(tester);
    expect(await changes(tester), 0);
    scroll.jumpTo(0);
    await changes(tester);
    expect(await changes(tester), greaterThan(2));
  });
}
