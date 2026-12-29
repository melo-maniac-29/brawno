import 'dart:math';

import 'package:fit_app/app.dart';
import 'package:fit_app/plans/choose_page.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/open_workout.dart';
import 'package:fit_app/workout/routine_editor.dart';
import 'package:material_ui/material_ui.dart';

/// What was chosen, kept while going back and forth between the steps.
class SetupChoices {
  Place place = Place.gym;
  var days = 3;

  /// The routines of each plan looked at, with the changes made to them.
  final drafts = <String, List<Draft>>{};
}

/// Where and how often, which picks the plans to choose from.
class SetupPage extends StatefulWidget {
  const SetupPage(this.choices, {super.key, this.first = false});
  final SetupChoices choices;

  /// The first time in the app, which also offers the ways round a ready plan.
  final bool first;

  @override
  State<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<SetupPage> {
  SetupChoices get _choices => widget.choices;

  /// A second tap, before the next page has covered this one.
  bool get _covered => !ModalRoute.of(context)!.isCurrent;

  void _showPlans() {
    if (_covered) return;
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            ChoosePage(place: _choices.place, days: _choices.days, drafts: _choices.drafts, onOwn: _ownRoutine),
      ),
    );
  }

  Future<void> _ownRoutine() async {
    // It is asked for here or on the list of plans, whichever is on top.
    final navigator = Navigator.of(context);
    final saved = await navigator.push<Edited>(MaterialPageRoute(builder: (_) => const RoutineEditor()));
    if (saved != null) await goHome(navigator);
  }

  Future<void> _justStart() async {
    if (_covered) return;
    final navigator = Navigator.of(context);
    await openWorkout(context, onRunning: () => goHome(navigator));
  }

  Future<void> _useUnit({required bool pounds}) =>
      attempt(context, () => changeSettings(settings.value.change(pounds: pounds)));

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      // The button of the step before was about here; a double tap must not press this one.
      child: Settle(
        child: Column(
          children: [
            TopBar(
              left: TextAction('Back', () => Navigator.maybePop(context)),
              right: widget.first ? TextAction('Just start', _justStart, end: true) : null,
            ),
            Expanded(child: ListView(children: _questions(context))),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  MainButton('Show plans', _showPlans),
                  if (widget.first)
                    Center(child: TextAction('I have my own routine', () => _covered ? null : _ownRoutine())),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  List<Widget> _questions(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget question(String words, {double top = 24}) => Padding(
      padding: EdgeInsets.fromLTRB(24, top, 24, 16),
      child: Semantics(header: true, child: Text(words, style: text.headlineLarge!.copyWith(fontSize: 32))),
    );
    return [
      question('Where do you train?'),
      for (final (place, name, under) in const [
        (Place.gym, 'Gym', 'Machines, barbells and dumbbells'),
        (Place.dumbbells, 'Home, with dumbbells', 'No bench needed'),
        (Place.none, 'No equipment', 'Just a bit of floor'),
      ])
        _PlaceRow(name, under, chosen: _choices.place == place, onTap: () => setState(() => _choices.place = place)),
      question('Days a week?', top: 40),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var days = 1; days <= 6; days++)
              Expanded(
                child: _Day(days, chosen: _choices.days == days, onTap: () => setState(() => _choices.days = days)),
              ),
          ],
        ),
      ),
      if (widget.first)
        ValueListenableBuilder(
          valueListenable: settings,
          builder: (context, now, _) => Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [
                Text(
                  'Weights in ${weightUnit(pounds: now.pounds)}',
                  style: TextStyle(color: context.colors.dim),
                ),
                TextAction('Use ${weightUnit(pounds: !now.pounds)}', () => _useUnit(pounds: !now.pounds), end: true),
              ],
            ),
          ),
        ),
    ];
  }
}

/// One place to train. The chosen one is lifted and marked.
class _PlaceRow extends StatelessWidget {
  const _PlaceRow(this.name, this.under, {required this.chosen, required this.onTap});
  final String name, under;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        child: ColoredBox(
          color: chosen ? c.up : Colors.transparent,
          child: Ruled(
            line: false,
            minHeight: 80,
            selected: chosen,
            onTap: onTap,
            child: Row(
              spacing: 16,
              children: [
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: text.titleMedium!.copyWith(
                          fontSize: 20,
                          color: chosen ? c.ink : c.dim,
                          fontWeight: chosen ? FontWeight.w700 : null,
                        ),
                      ),
                      Text(under, style: text.bodySmall!.copyWith(color: c.dim)),
                    ],
                  ),
                ),
                if (chosen)
                  DecoratedBox(
                    decoration: ShapeDecoration(color: c.ink, shape: const SlantBorder(radius: 0, lean: 0.56)),
                    child: const SizedBox(width: 28, height: 10),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One number of days, a slanted block.
class _Day extends StatelessWidget {
  const _Day(this.days, {required this.chosen, required this.onTap});
  final int days;
  final bool chosen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: chosen,
      inMutuallyExclusiveGroup: true,
      label: '${plural(days, 'day')} a week',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 72,
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Leaning as a whole, so neighbours stay close along their slanted sides.
              Positioned.fill(
                left: 3,
                right: 3,
                child: Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.skewX(-14 * pi / 180),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: chosen ? c.ink : c.up2,
                      borderRadius: const BorderRadius.all(Radius.circular(3)),
                    ),
                  ),
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '$days',
                  style: Theme.of(context).textTheme.headlineLarge!
                      .copyWith(fontSize: 32, color: chosen ? c.bg : c.dim),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
