import 'package:fit_app/app.dart';
import 'package:fit_app/plans/choose_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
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

/// Where one can train, as the first question names it.
const places = [
  (Place.gym, 'In a gym', 'Machines and weights'),
  (Place.dumbbells, 'At home, with dumbbells', 'No bench needed'),
  (Place.none, 'At home, with nothing', 'A bit of floor is enough'),
];

/// One question on a page: its answers, and the button that goes on.
class _Question extends StatelessWidget {
  const _Question(this.number, this.words, this.answers, {required this.next, this.button = 'Next', this.under});
  final int number;
  final String words, button;
  final List<Widget> answers;
  final VoidCallback next;

  /// Under the button.
  final Widget? under;

  @override
  Widget build(BuildContext context) {
    final foot = _read(
      2,
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          // Without words under it the button still stands where it did on the other questions.
          children: [BigButton(button, next), under ?? const SizedBox(height: 48)],
        ),
      ),
    );
    // Large words on a short screen leave no room to hold the foot down: it follows the answers.
    final follows = isBigText(context) && MediaQuery.sizeOf(context).height < 700;
    return Scaffold(
      body: SafeArea(
        // The tap that brought this page was about here; a double tap must not answer it.
        child: Settle(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // The way back is read last, after the question, its answers and the foot.
              _read(
                3,
                PageHead(
                  action: Text('$number of 3', style: AppType.small.copyWith(color: context.colors.dim)),
                ),
              ),
              Expanded(
                child: _read(
                  1,
                  ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                        child: Headline(words, AppType.question, header: true),
                      ),
                      ...answers,
                      if (follows) foot,
                    ],
                  ),
                ),
              ),
              if (!follows) foot,
            ],
          ),
        ),
      ),
    );
  }

  static Widget _read(double order, Widget child) =>
      Semantics(container: true, explicitChildNodes: true, sortKey: OrdinalSortKey(order), child: child);
}

/// Goes on from a question once, however often the button is tapped.
void _goOn(BuildContext context, Widget Function() next, {String? name}) {
  if (!ModalRoute.of(context)!.isCurrent) return;
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      settings: RouteSettings(name: name),
      builder: (_) => next(),
    ),
  );
}

class WherePage extends StatefulWidget {
  const WherePage(this.choices, {super.key});
  final SetupChoices choices;

  @override
  State<WherePage> createState() => _WherePageState();
}

class _WherePageState extends State<WherePage> {
  @override
  Widget build(BuildContext context) {
    final choices = widget.choices;
    // The gym is offered until something else was chosen.
    final chosen = choices.place ?? Place.gym;
    return _Question(
      1,
      'Where will you train?',
      [
        for (final (i, (place, name, under)) in places.indexed)
          Answer(
            name,
            under,
            marked: chosen == place,
            last: i == places.length - 1,
            onTap: () => setState(() => choices.place = place),
          ),
      ],
      next: () {
        choices.place = chosen;
        _goOn(context, () => DaysPage(choices), name: daysPageName);
      },
      under: QuietAction('I have my own plan', () => makeOwnPlan(context), centred: true),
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

  @override
  Widget build(BuildContext context) {
    final dim = AppType.small.copyWith(color: context.colors.dim);
    return _Question(
      2,
      'How many days a week?',
      [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              for (var days = 2; days <= 6; days++)
                Expanded(
                  child: _Day(days, marked: days == _days, onTap: () => setState(() => widget.choices.days = days)),
                ),
            ],
          ),
        ),
        _Week(_days),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
          child: Text('Not sure? Take 3. You can change it later.', style: dim),
        ),
      ],
      next: () {
        widget.choices.days = _days;
        _goOn(context, () => LiftedPage(widget.choices));
      },
      under: ValueListenableBuilder(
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
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 20,
        children: [
          Divider(height: 1, color: c.line),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 7; i++)
                  Text(
                    weekdayNames[i][0],
                    textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                    style: AppType.weight(
                      on.contains(i) ? 700 : 400,
                      15,
                    ).copyWith(color: on.contains(i) ? c.ink : c.dim),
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

class _LiftedPageState extends State<LiftedPage> {
  @override
  Widget build(BuildContext context) {
    final choices = widget.choices;
    // Without equipment there is nothing to lift.
    final lifting = choices.place != Place.none;
    final chosen = choices.start ?? Start.newToIt;
    return _Question(
      3,
      'Have you ${lifting ? 'lifted' : 'trained'} before?',
      [
        for (final (start, name, under) in [
          (Start.newToIt, 'I am new to it', 'Or starting again'),
          (Start.lifts, 'Yes, I already ${lifting ? 'lift' : 'train'}', 'For a few months or longer'),
          (Start.gently, 'I want to go gently', 'Slowly and carefully, or back after a long time'),
        ])
          Answer(
            name,
            under,
            marked: chosen == start,
            last: start == Start.gently,
            onTap: () => setState(() => choices.start = start),
          ),
      ],
      button: 'Show my week',
      next: () {
        choices.start = chosen;
        _goOn(context, () => OfferedPage.of(choices));
      },
    );
  }
}

/// One answer, a row. The chosen one has the tick.
class Answer extends StatelessWidget {
  const Answer(this.name, this.under, {super.key, this.marked = false, this.last = false, required this.onTap});
  final String name, under;

  /// [last] closes the list with a line.
  final bool marked, last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = BorderSide(color: c.line);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: marked,
        child: InkWell(
          onTap: onTap,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 24),
            constraints: const BoxConstraints(minHeight: 64),
            decoration: BoxDecoration(
              border: Border(top: line, bottom: last ? line : BorderSide.none),
            ),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: AppType.list),
                      Text(under, style: AppType.small.copyWith(color: c.dim)),
                    ],
                  ),
                ),
                if (marked) const ChosenMark(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One number of days, large, the chosen one in ink over a bar.
class _Day extends StatelessWidget {
  const _Day(this.days, {required this.marked, required this.onTap});
  final int days;
  final bool marked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: marked,
      label: '${plural(days, 'day')} a week',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64, minWidth: 48),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 4,
            children: [
              Text(
                '$days',
                textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.2),
                style: AppType.day.copyWith(color: marked ? c.ink : c.dim),
              ),
              Container(width: 20, height: 2, color: marked ? c.ink : Colors.transparent),
            ],
          ),
        ),
      ),
    );
  }
}
