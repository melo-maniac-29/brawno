import 'package:fit_app/workout/sections.dart';
import 'package:fit_app/ui/shapes.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:fit_app/app.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/choices.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show PlannedSet, SetType, Values;
import 'package:fit_app/you/past_workout_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../fonts.dart';
import '../live_support.dart';
import '../progress_data.dart';
import '../support.dart';
import '../you_data.dart' hide bench;

final workout = SharedWorkout(
  name: 'Back and biceps',
  day: DateTime(2026, 12, 30),
  length: '47 min',
  sets: 17,
  rows: [
    (exercise: 'Lat pulldown', weight: '47.5 kg', other: null),
    (exercise: 'Barbell bent over row', weight: '65 kg', other: null),
    (exercise: 'Seated cable row', weight: '65 kg', other: null),
    (exercise: 'Face pull', weight: '30 kg', other: null),
    (exercise: 'Barbell curl', weight: '30 kg', other: null),
    (exercise: 'Sixth exercise', weight: '10 kg', other: null),
  ],
  best: (exercise: 'Lat pulldown', weight: '47.5', unit: 'kg', reps: 10, other: null, before: 'Before: 45 kg'),
);
final _day = DateTime(2026, 12, 30);

/// Everything written on the screen.
String written(WidgetTester t) =>
    [for (final text in t.widgetList<RichText>(find.byType(RichText))) text.text.toPlainText()].join(' | ');

void main() {
  useLiveModel();
  setUpAll(loadAppFonts);

  late Directory folder;
  final sent = <(String, Uint8List)>[];
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('share_test');
    choicesFolder = () async => folder;
    sent.clear();
    sendPicture = (name, png) async => sent.add((name, png));
  });
  tearDown(() {
    choosePhoto = () async => null;
    return folder.delete(recursive: true);
  });

  Widget card(Shared shared, {Look look = Look.words, Shape shape = Shape.tall, OnIt on = everything}) => Center(
    child: FittedBox(
      child: ShareCard(shared, look: look, shape: shape, on: on),
    ),
  );

  testWidgets('a workout with a long name keeps all of it on the picture', (t) async {
    final w = SharedWorkout(
      name: 'Chest, shoulders and triceps',
      day: _day,
      length: '47 min',
      sets: 17,
      rows: workout.rows,
      best: workout.best,
    );
    for (final shape in Shape.values) {
      for (final look in Look.values) {
        await t.show(card(w, look: look, shape: shape));
        for (final name in t.renderObjectList<RenderParagraph>(find.text('Chest, shoulders and triceps'))) {
          expect(name.didExceedMaxLines, isFalse, reason: '$shape $look');
        }
        expect(t.takeException(), isNull);
      }
    }
  });

  testWidgets('each picture in each shape and ground, with a long name and Malayalam, and nothing overflows', (
    t,
  ) async {
    final long = SharedWorkout(
      name: 'Fortylettersofonewordwithnospaceinitwhat',
      day: _day,
      length: '1 h 5 min',
      sets: 40,
      rows: [
        (exercise: 'ബാർബെൽ സ്ക്വാട്ട് ബാർബെൽ സ്ക്വാട്ട് ബാർബെൽ സ്ക്വാട്ട്', weight: '1000 kg', other: null),
        (exercise: 'Anexercisenamethatgoesonandonwithoutaspace', weight: null, other: '12 times'),
      ],
      best: (
        exercise: 'ബാർബെൽ സ്ക്വാട്ട്',
        weight: '1000',
        unit: 'kg',
        reps: 10,
        other: null,
        before: 'Before: 999 kg',
      ),
    );
    final week = SharedWeek(
      [
        (day: 'Mon', name: 'Chest, shoulders and triceps'),
        (day: 'Tue', name: 'Back and biceps'),
        (day: 'Wed', name: 'Legs'),
        (day: 'Thu', name: 'Legs'),
        (day: 'Fri', name: 'Legs'),
        (day: 'Sat', name: 'Legs'),
        (day: 'Sun', name: 'Legs'),
      ],
      from: _day,
      to: _day,
    );
    final year = SharedYear(
      title: '2026',
      count: 1043,
      weeksWith: 50,
      weeks: List.filled(52, 20),
      current: 51,
      lift: 'Barbell squat: 30 to 75 kg',
    );
    const lift = SharedLift(
      exercise: 'Barbell squat',
      now: '75',
      unit: 'kg',
      then: 'In January it was 30.',
      month: 'January',
    );
    for (final shared in <Shared>[workout, long, week, year, lift]) {
      for (final shape in Shape.values) {
        for (final look in shared is SharedWorkout ? Look.values : [Look.words]) {
          await t.show(card(shared, look: look, shape: shape));
          expect(t.takeException(), isNull, reason: '${shared.runtimeType} $shape $look');
        }
      }
    }
  });

  testWidgets('words: five exercises in Tall, four in Post, three in Square', (t) async {
    for (final (shape, shown) in [(Shape.tall, 5), (Shape.post, 4), (Shape.square, 3)]) {
      await t.show(card(workout, shape: shape));
      expect(find.textContaining(' kg'), findsNWidgets(shown), reason: '$shape');
      expect(find.text('Sixth exercise'), findsNothing);
    }
  });

  testWidgets('with weights off no weight is anywhere, and the best says only the times', (t) async {
    const off = (weights: false, best: true, date: true, name: true);
    for (final look in Look.values) {
      await t.show(card(workout, look: look, on: off));
      expect(written(t), isNot(contains('kg')), reason: '$look');
      expect(written(t), isNot(contains('47.5')), reason: '$look');
      expect(cardSays(workout, look, off), isNot(contains('kg')));
    }
    await t.show(card(workout, look: Look.best, on: off));
    expect(find.text('10\u00a0times', findRichText: true), findsOneWidget);
  });

  testWidgets('the date and the name can be taken off', (t) async {
    await t.show(card(workout, on: (weights: true, best: true, date: false, name: false)));
    expect(find.textContaining('December'), findsNothing);
    expect(find.byType(Wordmark), findsNothing);
  });

  testWidgets('a workout from the phone: the heaviest of each, its best and the muscles', (t) async {
    await t.core(() => lifted(DateTime(2026, 12, 20, 18), exercise: 'lat-pulldown', grams: 45000));
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18), exercise: 'lat-pulldown', grams: 47500));
    final shared = await t.core(() => sharedWorkout(id));
    expect(shared.rows.single.weight, '47.5 kg');
    expect((shared.best?.weight, shared.best?.before), ('47.5', 'Before: 45 kg'));
    expect(shared.done, '40 min, 1 set');
  });

  testWidgets('a warm-up set is in the count no more than in the rows', (t) async {
    final shared = await t.core(() async {
      final routine = await saveRoutine([
        item(bench, [
          const PlannedSet(setType: SetType.warmUp, target: Values(weightGrams: 20000, reps: 10), restS: 90),
          planned(grams: 40000, reps: 10),
        ]),
      ]);
      final workout = await store.startWorkout(routineId: routine, nowMs: _day.millisecondsSinceEpoch);
      for (final set in workout.exercises.single.sets) {
        await store.completeSet(setId: set.id, nowMs: _day.millisecondsSinceEpoch);
      }
      final ended = _day.millisecondsSinceEpoch + 60000;
      return sharedWorkout(await store.finishWorkout(name: 'x', notes: '', endedMs: ended, updateRoutine: false));
    });
    expect(shared.sets, 1);
  });

  testWidgets('the sets a person is told of leave the warm-up set out', (t) async {
    final workout = await t.core(() async {
      final routine = await saveRoutine([
        item(bench, [
          const PlannedSet(setType: SetType.warmUp, target: Values(weightGrams: 20000, reps: 10), restS: 90),
          planned(grams: 40000, reps: 10),
          planned(grams: 40000, reps: 10),
        ]),
      ]);
      return store.startWorkout(routineId: routine, nowMs: _day.millisecondsSinceEpoch);
    });
    expect(workingSets(workout), hasLength(2));
  });

  testWidgets('in pounds the picture is in pounds', (t) async {
    settings.value = await t.core(() => store.firstSettings(pounds: true, miles: true));
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18), grams: 45359));
    final shared = await t.core(() => sharedWorkout(id));
    expect(shared.rows.single.weight, '100 lb');
  });

  testWidgets('without weights an exercise says the times', (t) async {
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18), exercise: 'push-up', grams: null, reps: 15));
    final shared = await t.core(() => sharedWorkout(id));
    expect((shared.rows.single.weight, shared.rows.single.other), (null, '15 times'));
  });

  Future<int> twoWorkouts(WidgetTester t) async {
    await t.core(() => lifted(DateTime(2026, 12, 20, 18), grams: 20000));
    return t.core(() => lifted(DateTime(2026, 12, 30, 18), grams: 22500));
  }

  /// The sheet of "Share", and the file once it is written.
  Future<(int, int)> shareAndRead(WidgetTester t) async {
    await t.tap(find.text('Share'));
    for (var i = 0; i < 200 && sent.isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump();
    }
    return (await t.runAsync(() async {
      final image = (await (await ui.instantiateImageCodec(sent.last.$2)).getNextFrame()).image;
      return (image.width, image.height);
    }))!;
  }

  testWidgets('the first picture of a workout is orange, and no figure is offered', (t) async {
    final id = await twoWorkouts(t);
    await t.show(SharePage(() => sharedWorkout(id)));
    expect(find.text('Orange'), findsOneWidget);
    expect(find.text('Body'), findsNothing);
  });

  testWidgets('nothing goes out until Share is tapped, then a picture 1080 wide in the chosen shape', (t) async {
    final id = await twoWorkouts(t);
    await t.show(SharePage(() => sharedWorkout(id)));
    expect(sent, isEmpty);
    expect(await shareAndRead(t), (1080, 1920));
    expect(sent.single.$1, 'picture.png');

    await t.tapAndAnswer(find.text('Shape'));
    await t.tapAndAnswer(find.text('Square'));
    sent.clear();
    expect(await shareAndRead(t), (1080, 1080));
  });

  testWidgets('it opens as it was left, and weights off stay off the file', (t) async {
    final id = await twoWorkouts(t);
    await t.show(SharePage(() => sharedWorkout(id)));
    expect(find.text('4 things'), findsOneWidget);
    await t.tapAndAnswer(find.text('On it'));
    await t.tapAndAnswer(find.text('Weights'));
    await t.tapAt(const Offset(10, 10));
    await t.answer();
    expect(find.text('3 things'), findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.show(SharePage(() => sharedWorkout(id)));
    expect(find.text('3 things'), findsOneWidget);
    await shareAndRead(t);
    expect(written(t), isNot(contains(' kg')));
  });

  testWidgets('"Your best" is only there with a best', (t) async {
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18)));
    await t.show(SharePage(() => sharedWorkout(id)));
    // One look only, so nothing to choose.
    expect(find.text('Words'), findsNothing);
    expect(find.text('New best'), findsNothing);
    expect(find.text('A new best'), findsNothing);
  });

  testWidgets('the looks stand side by side, and the chosen one is told', (t) async {
    final id = await twoWorkouts(t);
    final handle = t.ensureSemantics();
    await t.show(SharePage(() => sharedWorkout(id)));
    final tops = [
      for (final name in ['Words', 'New best']) t.getTopLeft(find.text(name)).dy,
    ];
    expect(tops.toSet(), hasLength(1));
    expect(t.getSemantics(find.text('Words')).flagsCollection.isSelected, ui.Tristate.isTrue);
    await t.tapAndAnswer(find.text('New best'));
    expect(t.getSemantics(find.text('New best')).flagsCollection.isSelected, ui.Tristate.isTrue);
    handle.dispose();
  });

  testWidgets('a photo that cannot be read says so, and the picture stays', (t) async {
    final id = await twoWorkouts(t);
    choosePhoto = () async => Uint8List.fromList([1, 2, 3]);
    await t.show(SharePage(() => sharedWorkout(id)));
    await t.tapAndAnswer(find.text('Background'));
    // The photo leaves the phone once the picture is shared, so it is not said to stay.
    expect(find.text('It becomes part of the picture'), findsOneWidget);
    await t.tapAndAnswer(find.text('A photo of yours'));
    expect(find.text('That picture could not be opened'), findsOneWidget);
    expect(find.text('Orange'), findsOneWidget);
  });

  testWidgets('a past workout leads to its picture', (t) async {
    final id = await twoWorkouts(t);
    await t.show(PastWorkoutPage(id: id, now: () => DateTime(2026, 12, 30, 20)));
    await t.scrollUntilVisible(find.text('Share a picture'), 100);
    await t.tapAndAnswer(find.text('Share a picture'));
    expect(find.byType(SharePage), findsOneWidget);
    expect(sent, isEmpty);
  });

  testWidgets('a week: the days trained and what was done', (t) async {
    await t.core(() => lifted(DateTime(2026, 12, 28, 18)));
    await t.core(() => lifted(DateTime(2026, 12, 30, 18)));
    final week = await t.core(() => sharedWeek(DateTime(2026, 12, 30)));
    expect(week.days.map((d) => d.day), ['Mon', 'Wed']);
    await t.show(card(week));
    expect(find.text('2 days'), findsOneWidget);
    expect(find.text('28 December to 3 January 2027'), findsNothing);
    expect(find.textContaining('28 December to 3 January'), findsOneWidget);
  });

  testWidgets('what is read out is what that picture shows, and no more', (t) async {
    // Only as many exercises as the shape has room for.
    for (final (shape, shown) in [(Shape.tall, 5), (Shape.post, 4), (Shape.square, 3)]) {
      final said = cardSays(workout, Look.words, everything, shape: shape);
      expect(' kg'.allMatches(said), hasLength(shown), reason: '$shape');
      expect(said, isNot(contains('Sixth exercise')));
    }
    // With a photo there is no list, only the best.
    final photo = cardSays(workout, Look.words, everything, photo: true);
    expect(photo, 'Back and biceps, 47 min, 17 sets, Lat pulldown 47.5 kg, a new best');
    expect(cardSays(workout, Look.best, everything), 'A new best, Lat pulldown, 47.5 kg');
    final week = SharedWeek([(day: 'Mon', name: 'Legs')], from: _day, to: _day);
    expect(cardSays(week, Look.words, everything), '1 day, my whole week, Mon Legs');
  });

  testWidgets('a best is called new, not the best there is: a later one may have beaten it', (t) async {
    for (final look in [Look.best, Look.words]) {
      await t.show(card(workout, look: look));
      expect(written(t), isNot(contains('so far')));
    }
    await t.show(card(workout, look: Look.best));
    expect(find.text('A new best'), findsOneWidget);
  });

  testWidgets('a very long workout name keeps to its lines', (t) async {
    final long = SharedWorkout(
      name: List.filled(14, 'shoulders and chest').join(' '),
      day: _day,
      length: '1 h 5 min',
      sets: 40,
      rows: workout.rows,
      best: workout.best,
    );
    for (final shape in Shape.values) {
      for (final look in Look.values) {
        await t.show(card(long, look: look, shape: shape));
        expect(t.takeException(), isNull, reason: '$shape $look');
      }
    }
  });

  testWidgets('the strongest lift obeys "Weights", and offers the switch', (t) async {
    const lift = SharedLift(
      exercise: 'Barbell squat',
      now: '75',
      unit: 'kg',
      then: 'In January it was 30.',
      month: 'January',
    );
    const off = (weights: false, best: true, date: true, name: true);
    await t.show(card(lift, on: off));
    expect(written(t), isNot(matches(RegExp(r'75|30|kg'))));
    expect(find.text('Stronger than in January.'), findsOneWidget);
    expect(cardSays(lift, Look.words, off), 'Barbell squat, Stronger than in January.');

    await t.show(SharePage(() async => lift));
    await t.tapAndAnswer(find.text('On it'));
    expect(find.text('Weights'), findsOneWidget);
  });

  testWidgets('added weight has its plus', (t) async {
    await t.core(() => lifted(DateTime(2026, 11, 2, 18), exercise: 'chin-ups', grams: 5000));
    await t.core(() => lifted(DateTime(2026, 12, 2, 18), exercise: 'chin-ups', grams: 10000));
    final grown = (await t.core(() => strongestOf(2026)))!;
    expect(grownLine(grown), endsWith(': +5 to +10 kg'));
    expect((sharedLift(grown).now, sharedLift(grown).then), ('+10', 'In November it was +5.'));
  });

  testWidgets('the whole page holds at 320 wide with text at 200%', (t) async {
    final id = await twoWorkouts(t);
    await t.show(SharePage(() => sharedWorkout(id)), textScale: 2, dark: false);
    t.view.physicalSize = const Size(320, 568);
    await t.answer();
    expect(t.takeException(), isNull);
    await expectLater(t, meetsGuideline(androidTapTargetGuideline));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    await t.ensureVisible(find.text('On it'));
    await t.pump();
    expect(t.takeException(), isNull);
  });
}
