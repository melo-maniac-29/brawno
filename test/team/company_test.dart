/// Names on pictures: only of friends who allow it, and only once switched on.
library;

import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/choices.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show WorkoutPerson;
import 'package:fit_app/team/company.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' show LibraryTester;
import '../live_support.dart';
import '../progress_data.dart';
import '../support.dart';
import 'rig.dart';

/// Everything written on the picture.
String onIt(WidgetTester t) => [
  for (final text in t.widgetList<RichText>(
    find.descendant(of: find.byType(ShareCard), matching: find.byType(RichText)),
  ))
    text.text.toPlainText(),
].join(' | ');

Company company({int count = 2, List<String> names = const [], bool most = false}) =>
    (count: count, most: most, names: Future.value(names));

void main() {
  useLiveModel();
  setUp(() => choicesFolder = () async => throw UnsupportedError('nothing kept'));

  Future<void> tapAndAnswer(WidgetTester t, Finder found) async {
    await t.pump(const Duration(milliseconds: 500));
    await t.ensureVisible(found);
    await t.pump(const Duration(milliseconds: 500));
    await t.tap(found);
    await t.answer();
  }

  testWidgets('a workout’s picture counts the friends, and names those who allow it once switched on', (t) async {
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18)));
    await t.load(SharePage(() => sharedWorkout(id), company: () async => company(names: ['Ayla Demir'])));
    expect(onIt(t), contains('with 2 friends'));
    expect(onIt(t), isNot(contains('Ayla')));
    await tapAndAnswer(t, find.text('On it'));
    await tapAndAnswer(t, find.text('Name Ayla Demir'));
    expect(onIt(t), contains('with Ayla and 1 friend'));
    await tapAndAnswer(t, find.text('With 2 friends'));
    expect(onIt(t), isNot(contains('with ')));
  });

  testWidgets('where it is not known who allows it, there is no name', (t) async {
    final id = await t.core(() => lifted(DateTime(2026, 12, 30, 18)));
    await t.load(SharePage(() => sharedWorkout(id), company: () async => company(count: 1)));
    expect(onIt(t), contains('with 1 friend'));
    await tapAndAnswer(t, find.text('On it'));
    expect(find.textContaining('Name '), findsNothing);
  });

  testWidgets('a year’s picture says who it was most often with only when switched on', (t) async {
    const year = SharedYear(title: '2026', count: 40, weeksWith: 20, weeks: [1, 2, 0], current: 2);
    await t.load(
      SharePage(() async => year, company: () async => company(count: 1, names: ['Ayla Demir'], most: true)),
    );
    expect(onIt(t), isNot(contains('with')));
    await tapAndAnswer(t, find.text('On it'));
    await tapAndAnswer(t, find.text('Name Ayla Demir'));
    expect(onIt(t), contains('Most often with Ayla'));
  });

  testWidgets('who allows their name is asked of the service, and nobody is named without it', (t) async {
    final rig = Rig();
    rig.service.answers['GET /v1/me/friends'] = {
      'items': [
        {'id': asha, 'handle': null, 'name': 'Asha Menon', 'may_name': true},
        {'id': ravi, 'handle': null, 'name': 'Ravi'},
      ],
      'next': null,
    };
    await rig.open(t);
    final workout = await t.core(() => lifted(DateTime(2026, 12, 30, 18)));
    await t.core(
      () => store.setWorkoutPeople(
        id: workout,
        people: const [
          // The name they had then.
          WorkoutPerson(account: asha, name: 'Ash'),
          WorkoutPerson(account: ravi, name: 'Ravi'),
          WorkoutPerson(account: meera, name: 'Meera'),
        ],
      ),
    );
    final with_ = (await t.core(() => companyOf(workout)))!;
    expect(with_.count, 3);
    expect(await t.core(() => with_.names), ['Asha Menon']);
    final year = (await t.core(() => mostOftenWith(DateTime(2026), DateTime(2027))))!;
    expect((year.most, year.count), (true, 1));
    expect(await t.core(() => year.names), ['Asha Menon']);
    rig.service.offline = true;
    expect(await t.core(() async => (await companyOf(workout))!.names), isEmpty);
    await rig.close(t);
  });
}
