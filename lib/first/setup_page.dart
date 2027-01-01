import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/plans/choose_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The names of the pages of the questions, to go back to one.
const wherePageName = 'setup/where', daysPageName = 'setup/days';

/// What was answered, kept while going back and forth. Nothing is chosen for anyone.
class SetupChoices {
  Place? place;
  int? days;
  Start? start;
}

/// Builds the editor for one's own plan; saved, it ends the first time.
Future<void> makeOwnPlan(BuildContext context) async {
  if (!ModalRoute.of(context)!.isCurrent) return;
  final navigator = Navigator.of(context);
  final saved = await navigator.push<int>(MaterialPageRoute(builder: (_) => const RoutineEditor()));
  if (saved != null) await goHome(navigator);
}

/// Where one can train, for the first pages and for Today without a plan.
const places = [
  (Place.gym, 'Gym', 'Machines and weights', Icons.fitness_center),
  (Place.dumbbells, 'Home, with dumbbells', 'No bench needed', Icons.home_outlined),
  (Place.none, 'No equipment', 'A bit of floor is enough', Icons.self_improvement),
];

/// One question on a page. A tap is the answer and goes on.
class _Question extends StatelessWidget {
  const _Question(this.words, this.answers, {required this.sun, this.foot, this.gap = 20});
  final String words;

  /// How high the sun stands, 0 to 1.
  final double sun;
  final List<Widget> answers;
  final Widget? foot;
  final double gap;

  @override
  Widget build(BuildContext context) {
    // Large words on a short screen leave no room to hold the foot down: it follows the answers.
    final follows = isBigText(context) && MediaQuery.sizeOf(context).height < 700;
    final foot = this.foot == null
        ? null
        : _read(2, Padding(padding: const EdgeInsets.fromLTRB(24, 12, 24, 12), child: this.foot));
    return _page(context, follows ? foot : null, follows ? null : foot);
  }

  Widget _page(BuildContext context, Widget? within, Widget? below) =>
      Night(child: Builder(builder: (context) => _scaffold(context, within, below)));

  Widget _scaffold(BuildContext context, Widget? within, Widget? below) {
    final screen = MediaQuery.sizeOf(context);
    final sunrise = !isBigText(context) && screen.height >= 700;
    return Scaffold(
      body: Stack(
        children: [
          // The sun is the progress: a step higher with every answer.
          if (sunrise) FirstSky(height: screen.height * 0.29, x: 0.77, y: 0.52 - 0.13 * sun, radius: 0.107),
          SafeArea(
            // The tap that brought this page was about here; a double tap must not answer it.
            child: Settle(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The way back is read last, after the question, its answers and the foot.
                  _read(3, const PageHead()),
                  Expanded(
                    child: _read(
                      1,
                      ListView(
                        padding: EdgeInsets.zero,
                        children: [
                          if (sunrise)
                            SizedBox(height: max(0, screen.height * 0.235 - MediaQuery.paddingOf(context).top - 64)),
                          Padding(
                            padding: EdgeInsets.fromLTRB(24, 12, 24, gap),
                            child: Headline(words, AppType.question, header: true),
                          ),
                          ...answers,
                          ?within,
                        ],
                      ),
                    ),
                  ),
                  ?below,
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  static Widget _read(double order, Widget child) =>
      Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);
}

/// Lights the answer that was tapped, then goes on once.
mixin _Answering<T extends StatefulWidget> on State<T> {
  Object? lit;

  Future<void> answer(Object value, VoidCallback keep, {required Widget Function() next, String? name}) async {
    if (lit != null || !ModalRoute.of(context)!.isCurrent) return;
    keep();
    final shown = motion(context, 120);
    setState(() => lit = value);
    if (shown != Duration.zero) await Future<void>.delayed(shown);
    if (!mounted) return;
    // Back was pressed while the answer was lit: this page is on its way out.
    if (!ModalRoute.of(context)!.isCurrent) return setState(() => lit = null);
    final gone = Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: RouteSettings(name: name),
        builder: (_) => next(),
      ),
    );
    await gone;
    if (mounted) setState(() => lit = null);
  }
}

class WherePage extends StatefulWidget {
  const WherePage(this.choices, {super.key});
  final SetupChoices choices;

  @override
  State<WherePage> createState() => _WherePageState();
}

class _WherePageState extends State<WherePage> with _Answering<WherePage> {
  Future<void> _justStart() async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    final navigator = Navigator.of(context);
    await openWorkout(context, onRunning: () => goHome(navigator));
  }

  @override
  Widget build(BuildContext context) {
    final choices = widget.choices;
    return _Question(
      'Where will you train?',
      sun: 0,
      [
        for (final (place, name, under, icon) in places)
          Answer(
            name,
            under,
            icon: icon,
            marked: choices.place == place,
            // The gym is offered until something else was chosen.
            lit: lit == place || (lit == null && choices.place == null && place == Place.gym),
            onTap: () => answer(place, () => choices.place = place, next: () => DaysPage(choices), name: daysPageName),
          ),
      ],
      foot: Column(
        children: [
          QuietAction('I have my own plan', () => makeOwnPlan(context), centred: true),
          // It starts a workout at once, and with the online part one signs in first.
          if (online == null) QuietAction('Skip, I know what to do', _justStart, centred: true),
        ],
      ),
    );
  }
}

class DaysPage extends StatefulWidget {
  const DaysPage(this.choices, {super.key});
  final SetupChoices choices;

  @override
  State<DaysPage> createState() => _DaysPageState();
}

class _DaysPageState extends State<DaysPage> {
  Future<void> _useUnit({required bool pounds}) =>
      attempt(context, () => changeSettings(settings.value.change(pounds: pounds)));

  int get _days => widget.choices.days ?? 3;

  void _next() {
    if (!ModalRoute.of(context)!.isCurrent) return;
    widget.choices.days = _days;
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LiftedPage(widget.choices)));
  }

  @override
  Widget build(BuildContext context) {
    // This page is night in both themes; this context is above that.
    final dim = AppType.small.copyWith(color: AppColors.dark.dim);
    return _Question(
      'How many days a week?',
      gap: 28,
      sun: 0.5,
      [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            spacing: 4,
            children: [
              for (var days = 2; days <= 6; days++)
                Expanded(
                  child: _Day(days, marked: days == _days, onTap: () => setState(() => widget.choices.days = days)),
                ),
            ],
          ),
        ),
        _Week(_days),
      ],
      foot: Column(
        children: [
          BigButton('Next', _next),
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text('Not sure? Take 3. You can change it later.', textAlign: TextAlign.center),
          ),
          ValueListenableBuilder(
            valueListenable: settings,
            builder: (context, now, _) => Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text('Weights in ${weightUnit(pounds: now.pounds)}', style: dim),
                QuietAction('Use ${weightUnit(pounds: !now.pounds)}', () => _useUnit(pounds: !now.pounds)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The week a plan of so many days has, as rust/plan spreads it.
class _Week extends StatelessWidget {
  const _Week(this.days);
  final int days;

  static const _spread = {
    2: [0, 3],
    3: [0, 2, 4],
    4: [0, 1, 3, 4],
    5: [0, 1, 2, 3, 4],
    6: [0, 1, 2, 3, 4, 5],
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = _spread[days]!;
    final names = [for (final i in on) weekdayNames[i]];
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 7; i++)
                  Column(
                    spacing: 6,
                    children: [
                      SizedBox.square(
                        dimension: 36,
                        child: Center(
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: on.contains(i) ? c.hot : c.planned,
                              shape: const CircleBorder(),
                            ),
                            child: SizedBox.square(dimension: on.contains(i) ? 36 : 6),
                          ),
                        ),
                      ),
                      Text(
                        weekdayNames[i][0],
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                        style: AppType.small,
                      ),
                    ],
                  ),
              ],
            ),
          ),
          Text(
            days == 6
                ? 'Monday to Saturday. Sunday to recover.'
                : '${names.join(', ')}.${days < 4 ? ' A day between them to recover.' : ''}',
            style: AppType.text,
          ),
        ],
      ),
    );
  }
}

class LiftedPage extends StatefulWidget {
  const LiftedPage(this.choices, {super.key});
  final SetupChoices choices;

  @override
  State<LiftedPage> createState() => _LiftedPageState();
}

class _LiftedPageState extends State<LiftedPage> with _Answering<LiftedPage> {
  @override
  Widget build(BuildContext context) {
    final choices = widget.choices;
    // Without equipment there is nothing to lift.
    final lifting = choices.place != Place.none;
    return _Question('Have you ${lifting ? 'lifted' : 'trained'} before?', sun: 1, [
      for (final (start, name, under) in [
        (Start.newToIt, 'I am new to it', 'Or starting again'),
        (Start.lifts, 'Yes, I already ${lifting ? 'lift' : 'train'}', 'For a few months or longer'),
        (Start.gently, 'I want to go gently', 'Slowly and carefully, or back after a long time'),
      ])
        Answer(
          name,
          under,
          marked: choices.start == start,
          lit: lit == start,
          onTap: () => answer(start, () => choices.start = start, next: () => OfferedPage.of(choices)),
        ),
    ]);
  }
}

/// One answer, a soft pill. The one given before is orange.
class Answer extends StatelessWidget {
  const Answer(
    this.name,
    this.under, {
    super.key,
    this.marked = false,
    this.lit = false,
    this.side = 16,
    required this.onTap,
    this.icon,
  });
  final IconData? icon;

  /// The margin left and right; 0 where the page already has its own.
  final double side;
  final String name, under;
  final bool marked, lit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: marked,
        child: Padding(
          padding: EdgeInsets.fromLTRB(side, 0, side, 10),
          child: Material(
            color: marked || lit ? c.hot : c.up,
            borderRadius: const BorderRadius.all(Radius.circular(44)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Container(
                constraints: BoxConstraints(minHeight: side == 0 ? 76 : 88),
                padding: EdgeInsets.fromLTRB(icon == null || isBigText(context) ? 28 : 16, 12, 24, 12),
                alignment: Alignment.centerLeft,
                child: Row(
                  spacing: 16,
                  children: [
                    if (icon != null && !isBigText(context))
                      ExcludeSemantics(
                        child: CircleAvatar(
                          radius: 30,
                          backgroundColor: marked || lit ? c.ink.withValues(alpha: 0.25) : c.up2,
                          child: Icon(icon, size: 28, color: marked || lit ? c.onHot : c.ink),
                        ),
                      ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            style: AppType.weight(
                              600,
                              21,
                            ).copyWith(height: 1.2, color: marked || lit ? c.onHot : c.ink),
                          ),
                          Text(under, style: AppType.small.copyWith(color: marked || lit ? c.onHot : c.dim)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One number of days, a round one.
class _Day extends StatelessWidget {
  const _Day(this.days, {required this.marked, required this.onTap});
  final int days;
  final bool marked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final on = marked;
    return Semantics(
      button: true,
      selected: marked,
      label: '${plural(days, 'day')} a week',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: on ? c.hot : c.up, shape: const CircleBorder()),
          child: AspectRatio(
            aspectRatio: 1,
            child: Center(
              child: Text(
                '$days',
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                style: AppType.day.copyWith(
                  fontSize: 34,
                  letterSpacing: max(-1.2, AppType.day.letterSpacing!),
                  color: on ? c.onHot : c.ink,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
