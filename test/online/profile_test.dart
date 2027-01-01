// The profile page for others and for oneself, what people see, and the rows under You.
import 'package:fit_app/app.dart';
import 'package:fit_app/online/account_rows.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/add_page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/graphs.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/src/rust/api/store.dart' show setDate;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/you/settings_page.dart';
import 'package:fit_app/you/you_tab.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../library_support.dart' hide bench, planned;
import '../live_support.dart' show bench, item, planned, saveRoutine;
import '../progress_data.dart';
import '../support.dart';
import 'fake.dart';

const _id = 'b0000000000000000000000000000000';

void main() {
  useRealStore();
  useFakeClips();
  tearDown(() {
    online = null;
    team = null;
  });

  // A Wednesday.
  final now = DateTime(2026, 12, 30, 19);
  final graphs = <String, Object?>{
    'year': {'weeks': '${'-' * 49}103', 'to': '2026-12-21'},
    'lift': {
      'exercise': 'barbell-squat',
      'reps': 5,
      'from': '2026-10',
      'weights': [60000, null, 75000],
    },
    'week': {
      'of': '2026-12-28',
      'days': [
        {'name': 'Legs', 'done': 1},
        null,
        {'name': 'Upper body', 'done': 0},
        null,
        null,
        null,
        null,
      ],
    },
  };

  Map<String, Object?> profile({bool follows = false, bool followsMe = false, bool shows = true}) => {
    'id': _id,
    'handle': 'vishnu_m',
    'name': 'Vishnu Menon',
    'line': 'Deadlifts and dosa.',
    'town': 'Thrissur',
    'links': <Object>[],
    'avatar': 'a1bfaaaaaaaaa',
    'follows': follows,
    'follows_me': followsMe,
    if (shows) ...graphs,
  };

  FakeService service(Map<String, Object?> of) => FakeService()
    ..answers.addAll({
      'GET /v1/profiles/vishnu_m': of,
      'GET /v1/profiles/vishnu_m/plans': {'items': <Object>[], 'next': null},
      'GET /v1/me/plans': {'items': <Object>[], 'next': null},
    });

  Future<void> open(WidgetTester tester, Widget page, {double textScale = 1, Size? size}) async {
    await tester.show(page, textScale: textScale);
    tester.view.physicalSize = size ?? const Size(360, 2400);
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> hit(WidgetTester tester, Finder found) async {
    await tester.ensureVisible(found);
    await tester.pump();
    await tester.tap(found);
    await tester.answer();
    await tester.pump(const Duration(seconds: 1));
  }

  Widget person() => PersonPage('vishnu_m', now: () => now);

  testWidgets('a screen reader hears the person, then one sentence for each graph', (tester) async {
    final handle = tester.ensureSemantics();
    online = await signedIn(service(profile(follows: true, followsMe: true)));
    await open(tester, person());
    for (final said in [
      'Friends',
      '5 workouts in 4 weeks. At most 3 in one week.',
      'Barbell squat, from 60 kilograms in October to 75 kilograms now.',
      'This week: Monday done, Wednesday planned. Upper body today.',
    ]) {
      expect(find.bySemanticsLabel(RegExp(RegExp.escape(said))), findsOneWidget, reason: said);
    }
    expect(find.textContaining('75\u00a0kg now'), findsOneWidget);
    expect(find.byType(FacePicture), findsOneWidget);
    handle.dispose();
  });

  testWidgets('what is not shown is not there', (tester) async {
    online = await signedIn(service(profile(shows: false)));
    await open(tester, person());
    expect(find.byType(YearGraph), findsNothing);
    expect(find.byType(LiftGraph), findsNothing);
    expect(find.byType(WeekGraph), findsNothing);
    expect(find.textContaining('nothing'), findsNothing);
  });

  testWidgets('a friend\'s page says one thing of the two: Friends, and no button to ask again', (tester) async {
    online = await signedIn(service(profile(follows: true, followsMe: true)));
    await open(tester, person());
    expect(find.textContaining('Friends'), findsOneWidget);
    expect(find.text('Asked'), findsNothing);
    expect(find.text('Add friend'), findsNothing);
    await hit(tester, find.byTooltip('More'));
    expect(find.text('Remove friend'), findsOneWidget);
  });

  testWidgets('the button is for where one stands with them', (tester) async {
    online = await signedIn(service(profile()));
    await open(tester, person());
    expect(find.text('Add friend'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final followed = service(profile(follows: true))..answers['DELETE /v1/follows/$_id'] = null;
    online = await signedIn(followed);
    await open(tester, person());
    expect(find.textContaining('You asked'), findsOneWidget);
    // What was asked can be taken back.
    await hit(tester, find.text('Asked'));
    expect(find.textContaining('Take back what you asked Vishnu'), findsOneWidget);
    await hit(tester, find.text('Keep asking'));
    expect(followed.requests.where((r) => r.startsWith('DELETE')), isEmpty);
    await hit(tester, find.text('Asked'));
    await hit(tester, find.text('Take back'));
    expect(followed.requests, contains('DELETE /v1/follows/$_id'));
    await tester.pumpWidget(const SizedBox());

    online = await signedIn(service(profile(follows: true, followsMe: true)));
    team = TeamSession(online!);
    await open(tester, person());
    expect(find.text('Plan a workout together'), findsOneWidget);
    await hit(tester, find.byTooltip('More'));
    expect(find.text('Remove friend'), findsOneWidget);
  });

  testWidgets('not there, blocked or under 18 all read alike', (tester) async {
    online = await signedIn(FakeService());
    await open(tester, person());
    expect(find.textContaining('This profile is not'), findsOneWidget);
    expect(find.text('The link may be wrong, or it is not open to you.'), findsOneWidget);
    expect(find.byType(FacePicture), findsNothing);
  });

  testWidgets('without internet, the profile as last seen, and it says from when', (tester) async {
    final fake = service(profile(follows: true));
    online = await signedIn(fake);
    await open(tester, person());
    await tester.pumpWidget(const SizedBox());
    fake.offline = true;
    await open(tester, person());
    expect(find.text('This is from today.'), findsOneWidget);
    expect(find.textContaining('75\u00a0kg now'), findsOneWidget);
    expect(sinceWords(DateTime(2026, 12, 22).millisecondsSinceEpoch, now), 'This is from 22 December.');
    expect(sinceWords(DateTime(2026, 12, 28).millisecondsSinceEpoch, now), 'This is from Monday.');
  });

  testWidgets('my own profile without internet and never seen offers to try again', (tester) async {
    final fake = service(profile());
    online = await signedIn(fake);
    fake.offline = true;
    await open(tester, const ProfilePage());
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('nothing overflows at 320 wide with text at 200%, with graphs and without', (tester) async {
    for (final shows in [true, false]) {
      online = await signedIn(service(profile(shows: shows, follows: true)));
      await open(tester, person(), textScale: 2, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
      for (var i = 0; i < 8; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 200));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('without plans there is no word about plans', (tester) async {
    online = await signedIn(service(profile(follows: true)));
    await open(tester, person());
    expect(find.textContaining('plans', findRichText: true), findsNothing);
    expect(find.textContaining('Plans'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    online = await signedIn(service(profile())..answers['GET /v1/me'] = FakeService.me());
    await open(tester, ProfilePage(now: () => now));
    expect(find.textContaining('plans'), findsNothing);
    expect(find.textContaining('Plans'), findsNothing);
  });

  testWidgets('with an account, I stand at the top of You, over the count', (tester) async {
    final fake = service(profile())..answers['GET /v1/me'] = FakeService.me();
    fake.answers['GET /v1/me/following'] = {
      'items': [
        {'id': _id, 'handle': 'vishnu_m', 'name': 'Vishnu Menon'},
      ],
      'next': null,
    };
    online = await signedIn(fake);
    await tester.runAsync(() => lifted(DateTime.now().subtract(const Duration(days: 8))));
    await tester.runAsync(() => lifted(DateTime.now().subtract(const Duration(days: 1))));
    await tester.runAsync(() => refreshAccount(online!, now));
    await open(tester, const Scaffold(body: YouTab()));
    double top(Finder found) => tester.getTopLeft(found).dy;
    final me = find.text('Your profile');
    expect(top(me), lessThan(top(find.text('Body weight'))));
    expect(
      tester.getSize(find.ancestor(of: me, matching: find.byType(InkWell)).first).height,
      greaterThanOrEqualTo(48),
    );
  });

  group('mine', () {
    late Map<String, Object?> shown;
    late FakeService mine;

    setUp(() {
      shown = {
        'n': 0,
        'year': {'for': 'nobody'},
        'lift': {'for': 'nobody'},
        'week': {'for': 'nobody'},
        'may_name': false,
      };
      mine = FakeService()
        ..answers.addAll({
          'GET /v1/me': FakeService.me(),
          'GET /v1/me/shown': ((Asked _) => shown),
          'PUT /v1/me/shown': (Asked a) => shown = {...shown, ...(a.body! as Map).cast<String, Object?>()},
          'GET /v1/me/plans': {'items': <Object>[], 'next': null},
        });
    });

    Future<void> trained(WidgetTester tester) => tester.runAsync(() async {
      for (final at in [DateTime(2026, 11, 3, 18), DateTime(2026, 12, 22, 18)]) {
        await lifted(at, exercise: 'barbell-squat', grams: at.month == 11 ? 60000 : 75000);
      }
    });

    Future<void> seeAs(WidgetTester tester, String who) async {
      await hit(tester, find.bySemanticsLabel(RegExp('^See it as ')));
      await hit(tester, find.text(who).last);
    }

    testWidgets('with no second month yet, my lift is its last set, and a line is to come', (tester) async {
      online = await signedIn(mine);
      await tester.runAsync(() => lifted(DateTime(2026, 12, 22, 18), exercise: 'barbell-squat', grams: 60000));
      await open(tester, ProfilePage(now: () => now));
      expect(find.text('60\u00a0kg, 10\u00a0times'), findsOneWidget);
      expect(find.text('A line comes after a few more workouts.'), findsOneWidget);
      expect(find.text('so far, all last week'), findsOneWidget);
      await seeAs(tester, 'A friend');
      expect(find.text('A line comes after a few more workouts.'), findsNothing);
    });

    testWidgets('on a day of rest with nothing more this week, my week says what is next week', (tester) async {
      online = await signedIn(mine);
      await tester.runAsync(() async {
        await lifted(DateTime(2026, 12, 28, 18), exercise: 'barbell-squat', grams: 60000);
        final routine = await saveRoutine([item(bench, List.filled(3, planned(reps: 8)))], name: 'Push');
        await setDate(date: '2027-01-04', routineId: routine);
      });
      await open(tester, ProfilePage(now: () => now));
      expect(find.text('Rest today. Monday: Push.'), findsOneWidget);
    });

    testWidgets('with nothing done yet the one thing to do is to add a friend', (tester) async {
      online = await signedIn(mine);
      await open(tester, ProfilePage(now: () => now));
      expect(find.text('Make it yours'), findsOneWidget);
      expect(find.text('Add a friend'), findsOneWidget);
      // The code itself stands on the page, not behind a button.
      expect(find.byType(MyCode), findsOneWidget);
      expect(find.widgetWithText(PillButton, 'My code'), findsNothing);
      expect(find.textContaining('See it as'), findsNothing);
      expect(find.text('Settings'), findsOneWidget);
    });

    testWidgets('what nobody sees is still drawn for me, and says so, and there one chooses who sees it', (
      tester,
    ) async {
      online = await signedIn(mine);
      await trained(tester);
      await open(tester, ProfilePage(now: () => now));
      expect(find.byType(YearGraph), findsOneWidget);
      expect(find.byType(LiftGraph), findsOneWidget);
      expect(mine.requests.where((r) => r.startsWith('PUT')), isEmpty);

      // One line says it, and one button leads to choosing.
      expect(find.text('Only you see this'), findsOneWidget);
      await hit(tester, find.text('Show it on my profile'));
      await hit(tester, find.text('My year'));
      expect(find.text('Who sees your year?'), findsOneWidget);
      await hit(tester, find.text('Friends'));
      expect((shown['year']! as Map)['for'], 'friends');
      expect((shown['lift']! as Map)['for'], 'nobody');
      Navigator.of(tester.element(find.byType(SeePage))).pop();
      await tester.answer();
      await tester.pump(const Duration(seconds: 1));
      expect(find.bySemanticsLabel('Who sees your year: Friends'), findsOneWidget);
      expect(find.text('Only you see this'), findsNothing);
    });

    testWidgets('see it as a friend or as anyone leaves out what they would not see', (tester) async {
      shown = {
        ...shown,
        'n': 3,
        'year': {'for': 'anyone'},
        'lift': {'for': 'friends'},
      };
      online = await signedIn(mine);
      await trained(tester);
      // One this week, so that there is a week to show.
      await tester.runAsync(() => lifted(DateTime(2026, 12, 29, 18), exercise: 'barbell-squat'));
      await tester.runAsync(() => agreeToShow(online!, true));
      await open(tester, ProfilePage(now: () => now));
      void sees({required bool year, required bool lift, required bool week}) {
        expect(find.byType(YearGraph), year ? findsOneWidget : findsNothing);
        expect(find.byType(LiftGraph), lift ? findsOneWidget : findsNothing);
        expect(find.byType(WeekGraph), week ? findsOneWidget : findsNothing);
      }

      sees(year: true, lift: true, week: true);
      final asked = mine.requests.length;
      await seeAs(tester, 'A friend');
      sees(year: true, lift: true, week: false);
      expect(find.bySemanticsLabel(RegExp('^Who sees')), findsNothing);
      await seeAs(tester, 'Anyone');
      sees(year: true, lift: false, week: false);
      await seeAs(tester, 'Me');
      sees(year: true, lift: true, week: true);
      expect(mine.requests, hasLength(asked), reason: 'nothing is asked for looking');
    });

    testWidgets('a new profile offers to make it yours, and a row goes once it is done', (tester) async {
      mine.answers['GET /v1/me'] = {...FakeService.me(), 'line': 'Mornings, mostly legs.'};
      online = await signedIn(mine);
      await open(tester, ProfilePage(now: () => now));
      expect(find.text('Make it yours'), findsOneWidget);
      expect(find.text('Draw your face'), findsOneWidget);
      expect(find.text('Say one line'), findsNothing);
      await hit(tester, find.text('Show your week to friends'));
      expect(find.text('Who sees your week?'), findsOneWidget);
      expect(mine.requests.where((r) => r.startsWith('PUT')), isEmpty, reason: 'opening the question sends nothing');
      await hit(tester, find.text('Friends'));
      expect((shown['week']! as Map)['for'], 'friends');
      expect(find.text('Show your week to friends'), findsNothing);
      expect(find.text('Show one lift'), findsOneWidget);
    });

    testWidgets('nobody, offline, says when it is deleted', (tester) async {
      shown = {
        ...shown,
        'n': 3,
        'year': {'for': 'friends'},
      };
      online = await signedIn(mine);
      await trained(tester);
      await open(tester, SeePage(now: () => now));
      mine.offline = true;
      await hit(tester, find.text('My year'));
      await hit(tester, find.text('Nobody').last);
      expect(find.text('It is deleted as soon as your phone is connected.'), findsOneWidget);
      // Or the next try stays waiting after the test.
      online!.dispose();
    });

    testWidgets('a choice that was dropped is said, under You and on the page, once', (tester) async {
      online = await signedIn(mine);
      await tester.runAsync(() => online!.keep(online!.current!, 'see', {'dropped': ''}));
      await open(tester, Scaffold(body: AccountRows(now: () => now)));
      expect(find.text('A choice of what people see was not saved'), findsOneWidget);
      await hit(tester, find.text('A choice of what people see was not saved'));
      expect(find.textContaining('was changed somewhere else'), findsOneWidget);
      await hit(tester, find.byTooltip('Back'));
      expect(find.text('A choice of what people see was not saved'), findsNothing);
    });

    testWidgets('training from this phone is shown only after a yes', (tester) async {
      shown = {
        ...shown,
        'n': 5,
        'year': {
          'for': 'friends',
          'data': {'weeks': '${'-' * 51}3', 'to': '2026-12-21'},
        },
      };
      online = await signedIn(mine);
      await trained(tester);
      await open(tester, ProfilePage(now: () => now));
      await hit(tester, find.text('Show it on my profile'));
      expect(find.byType(SeePage), findsOneWidget);
      await hit(tester, find.text('My year'));
      await hit(tester, find.text('Anyone in Brawno'));
      expect(find.text('Show the training on this phone on your profile?'), findsOneWidget);
      await hit(tester, find.text('No'));
      expect((shown['year']! as Map)['for'], 'friends');
      expect(mine.requests.where((r) => r.startsWith('PUT')), isEmpty);
      await hit(tester, find.text('My year'));
      await hit(tester, find.text('Anyone in Brawno'));
      await hit(tester, find.text('Yes'));
      expect((shown['year']! as Map)['for'], 'anyone');
      expect(((shown['year']! as Map)['data'] as Map)['weeks'], endsWith('00001'));
    });

    testWidgets('an exercise there is not enough of yet is said plainly', (tester) async {
      online = await signedIn(mine);
      await trained(tester);
      await tester.runAsync(() => online!.keep(online!.current!, 'see', {'exercise': 'barbell-deadlift'}));
      await open(tester, SeePage(now: () => now));
      expect(find.text('Not enough of Barbell deadlift yet to draw it'), findsOneWidget);
    });

    testWidgets('an exercise this app does not know has no name, and Nobody can still be chosen', (tester) async {
      shown = {
        ...shown,
        'n': 3,
        'lift': {
          'for': 'friends',
          'data': {
            'exercise': 'moon-squat',
            'reps': 5,
            'from': '2026-11',
            'weights': [60000, 75000],
          },
        },
      };
      online = await signedIn(mine);
      await trained(tester);
      await open(tester, SeePage(now: () => now));
      expect(find.text('One exercise over time'), findsOneWidget);
      await hit(tester, find.text('One exercise over time'));
      await hit(tester, find.text('Who sees it'));
      await hit(tester, find.text('Nobody').last);
      expect((shown['lift']! as Map)['for'], 'nobody');
    });

    testWidgets('the exercise is chosen from those with weights in two months', (tester) async {
      online = await signedIn(mine);
      await trained(tester);
      await open(tester, SeePage(now: () => now));
      expect(find.text('Barbell squat, month by month'), findsOneWidget);
      await hit(tester, find.text('One exercise over time'));
      expect(find.text('60 to 75 kg'), findsOneWidget);
      await hit(tester, find.text('Who sees it'));
      await hit(tester, find.text('Anyone in Brawno'));
      expect((shown['lift']! as Map)['for'], 'anyone');
      expect(((shown['lift']! as Map)['data'] as Map)['weights'], [60000, 75000]);
    });

    testWidgets('a service that does not know this yet shows nothing as saved', (tester) async {
      mine.answers['GET /v1/me/shown'] = FakeService.error(404, 'not_found');
      online = await signedIn(mine);
      await open(tester, SeePage(now: () => now));
      expect(find.textContaining('not possible right now'), findsOneWidget);
      expect(find.text('My year'), findsNothing);
    });

    testWidgets('a picture an older service drops is said not to be saved', (tester) async {
      mine.answers['PUT /v1/me/profile'] = null;
      online = await signedIn(mine);
      await open(
        tester,
        Scaffold(
          body: EditProfileForm(
            const Profile(id: FakeService.myId, name: 'Meera'),
            onSaved: () {},
          ),
        ),
      );
      await hit(tester, find.text('Change face'));
      await hit(tester, find.text('Use this'));
      await hit(tester, find.text('Save'));
      expect(find.textContaining('not the picture'), findsOneWidget);
    });

    testWidgets('a profile that was saved is not said to have failed when the picture cannot be looked up', (
      tester,
    ) async {
      mine.answers['PUT /v1/me/profile'] = null;
      mine.answers['GET /v1/me'] = FakeService.error(500, 'internal');
      online = await signedIn(mine);
      var saved = false;
      await open(
        tester,
        Scaffold(
          body: EditProfileForm(
            const Profile(id: FakeService.myId, name: 'Meera'),
            onSaved: () => saved = true,
          ),
        ),
      );
      await hit(tester, find.text('Change face'));
      await hit(tester, find.text('Use this'));
      await hit(tester, find.text('Save'));
      expect(saved, isTrue);
    });

    testWidgets('the first profile asks only for a name; a username is asked for when none made from it is free', (
      tester,
    ) async {
      mine.answers['PUT /v1/me/profile'] = FakeService.error(409, 'handle_taken');
      mine.answers['GET /v1/profiles/meera_pillai'] = profile();
      online = await signedIn(mine);
      await open(tester, const EditProfilePage(Profile(id: FakeService.myId)));
      expect(find.byType(TextField), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'Meera Pillai');
      await hit(tester, find.text('Save'));
      // Three were tried, then it is asked for, with the first one in the field.
      expect(mine.asked.where((a) => a.method == 'PUT'), hasLength(3));
      expect(find.byType(TextField), findsNWidgets(2));
      expect(tester.widget<TextField>(find.byType(TextField).last).controller!.text, 'meera_pillai');
      expect(find.textContaining('is taken. Try another.'), findsOneWidget);
    });
  });

  testWidgets('editing asks before it throws away what was typed', (tester) async {
    online = await signedIn(FakeService());
    await open(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) =>
                  const EditProfilePage(Profile(id: FakeService.myId, name: 'Meera', links: ['https://example.com/a'])),
            ),
          ),
          child: const Text('go'),
        ),
      ),
    );
    await hit(tester, find.text('go'));
    await hit(tester, find.byTooltip('Back'));
    expect(find.byType(EditProfilePage), findsNothing, reason: 'nothing changed, nothing asked');

    await hit(tester, find.text('go'));
    // Name, username, line, town and the one link there is: never empty fields.
    expect(find.byType(TextField), findsNWidgets(5));
    expect(find.text('Saving means you accept the rules.', findRichText: true), findsOneWidget);
    await hit(tester, find.text('Take out'));
    expect(find.byType(TextField), findsNWidgets(4));
    await hit(tester, find.byTooltip('Back'));
    expect(find.text('Leave without saving?'), findsOneWidget);
    await hit(tester, find.text('Keep editing'));
    expect(find.byType(EditProfilePage), findsOneWidget);
    // The line says how long it may still be only near the end.
    expect(find.textContaining('of 160'), findsNothing);
    await tester.enterText(find.byType(TextField).at(2), 'a' * 150);
    await tester.pump();
    expect(find.text('150 of 160'), findsOneWidget);
    await hit(tester, find.byTooltip('Back'));
    await hit(tester, find.text('Leave'));
    expect(find.byType(EditProfilePage), findsNothing);
  });

  testWidgets('the months under a year never run into the end of it', (tester) async {
    final monday = DateTime(2026, 12, 28);
    // Narrow and large, and on every day a year can end.
    for (final (width, scale) in const [(320.0, 1.0), (360.0, 1.0), (320.0, 2.0)]) {
      for (var week = 0; week < 52; week++) {
        final at = DateTime(monday.year, monday.month, monday.day - 7 * week);
        final year = YearMarksData.seen(List.filled(52, 2), at, running: false);
        await open(
          tester,
          Center(
            child: SizedBox(width: width - 48, child: MarkLabels(year, marksHeight: 88)),
          ),
          textScale: scale,
        );
        final boxes = [for (final text in find.byType(Text).evaluate()) tester.getRect(find.byWidget(text.widget))]
          ..sort((a, b) => a.left.compareTo(b.left));
        for (var i = 1; i < boxes.length; i++) {
          expect(boxes[i].left, greaterThanOrEqualTo(boxes[i - 1].right), reason: '$width at $scale, $at');
        }
      }
    }
  });

  group('a Nobody still waiting', () {
    Future<FakeService> waiting(WidgetTester tester) async {
      final fake = FakeService()
        ..answers['GET /v1/me/shown'] = {
          'n': 1,
          'year': {'for': 'friends'},
          'lift': {'for': 'nobody'},
          'week': {'for': 'friends'},
          'may_name': false,
        };
      online = await signedIn(fake);
      await tester.runAsync(() => loadShown(online!));
      fake.offline = true;
      await tester.runAsync(
        () => chooseShown(
          online!,
          (s) => s.withAudience(Graph.year, Audience.nobody).withAudience(Graph.week, Audience.nobody),
          now,
        ),
      );
      await open(tester, const AccountPage());
      return fake;
    }

    testWidgets('cannot be removed', (tester) async {
      await waiting(tester);
      expect(find.text(lessShownLabel), findsOneWidget);
      expect(find.text('Remove'), findsNothing);
      // Or its next try stays waiting after the test.
      online!.dispose();
    });

    testWidgets('is tried once more at signing out, and then said', (tester) async {
      await waiting(tester);
      await hit(tester, find.text('Sign out'));
      expect(find.textContaining('can still see your year and your week'), findsOneWidget);
      await hit(tester, find.text('Stay signed in'));
      expect(online!.signedIn, isTrue);
      online!.dispose();
    });
  });

  testWidgets('turning 18 while signed in is heard from any answer about me', (tester) async {
    final fake = FakeService()..answers['GET /v1/me'] = FakeService.me(adult: true);
    online = await signedIn(fake, adult: false);
    await open(tester, const SettingsPage());
    expect(find.text('What people see'), findsNothing);
    await tester.runAsync(() => online!.ask((api) => api.me()));
    await tester.answer();
    expect(find.text('What people see'), findsOneWidget);
    // And it stays so after a restart.
    final again = fakeOnline(fake, vault: online!.vault as FakeVault);
    await tester.runAsync(again.load);
    expect(again.adult, isTrue);
  });

  testWidgets('You has one row without an account, and me with one', (tester) async {
    online = fakeOnline(FakeService());
    await open(tester, const Scaffold(body: TrainWithOthers()));
    expect(find.text('Find friends and plan a workout. Needs an account, 18 and over'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final fake = service(profile())..answers['GET /v1/me'] = FakeService.me();
    fake.answers['GET /v1/me/following'] = {
      'items': [
        {'id': _id, 'handle': 'vishnu_m', 'name': 'Vishnu Menon'},
      ],
      'next': null,
    };
    online = await signedIn(fake);
    await tester.runAsync(() => refreshAccount(online!, now));
    await open(
      tester,
      Scaffold(
        body: Column(
          children: [
            AccountRows(now: () => now),
            const PeopleRow(),
          ],
        ),
      ),
    );
    expect(find.text('Your profile'), findsOneWidget);
    expect(find.text('Friends'), findsOneWidget);
    expect(settings.value.pounds, isFalse);
  });
}
