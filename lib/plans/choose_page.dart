/// The plan offered at the first start, and the other plans instead of it.
library;

import 'package:fit_app/first/setup_page.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The page of the one plan offered to the answers given.
class OfferedPage extends StatelessWidget {
  const OfferedPage({super.key, required this.place, required this.days, required this.start});

  /// From what was answered.
  factory OfferedPage.of(SetupChoices choices) =>
      OfferedPage(place: choices.place!, days: choices.days!, start: choices.start!);

  final Place place;
  final int days;
  final Start start;

  Future<(PlanCard, Plan)> _load() async {
    final card = await offeredWeek(place, days, start);
    return (card, await card.open());
  }

  @override
  Widget build(BuildContext context) => Loader(
    load: _load,
    failed: (message, again) => PlanFailed(again),
    header: const Material(child: SafeArea(child: PageHead())),
    builder: (context, data) {
      final (card, plan) = data;
      return PlanPage(
        plan,
        // Said only where what is offered is not what was asked for.
        offer: PlanOffer(
          card,
          place: place,
          start: start,
          why: days == card.days && start != Start.gently ? null : offerReason(place, days, start, card.days),
        ),
      );
    },
  );
}

typedef _Other = ({PlanCard card, Plan plan});

/// The other plans of this place and number of days, and the gentle one.
class OtherPlansPage extends StatelessWidget {
  const OtherPlansPage({super.key, required this.place, required this.start, required this.shown});
  final Place place;

  /// What was answered about having lifted.
  final Start start;

  /// The plan that was offered.
  final PlanCard shown;

  Future<List<_Other>> _load() async => [
    for (final card in await otherWeeks(place, shown, start)) (card: card, plan: await card.open()),
  ];

  Future<void> _open(BuildContext context, _Other other) async {
    if (!ModalRoute.of(context)!.isCurrent) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PlanPage(
          other.plan,
          offer: PlanOffer(other.card, place: place, start: start, fromOthers: true),
        ),
      ),
    );
  }

  /// Back to one of the questions, past the others.
  void _backTo(BuildContext context, String name) =>
      Navigator.popUntil(context, (route) => route.settings.name == name || route.isFirst);

  String _under(_Other other) {
    // Someone who does not lift is told first which plans are not meant for them.
    final about = (start == Start.lifts ? null : forLifters(other.plan)) ?? sentences(other.plan.about).firstOrNull;
    final home = other.card.id == gentleFile ? ', at home' : '';
    return [?about, '${other.card.minutes} min a day$home'].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final words = placeWords(place);
    final said = '${words[0].toUpperCase()}${words.substring(1)}, ${daysAWeek(shown.days)}';
    return Scaffold(
      body: SafeArea(
        child: Settle(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHead(),
              Expanded(
                child: Loader(
                  load: _load,
                  builder: (context, others) => ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
                        child: Headline('Other plans', AppType.question, header: true),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                        child: Text(said, style: AppType.text.copyWith(color: c.dim)),
                      ),
                      for (final other in others)
                        PlanLink(
                          title: held(other.card.title),
                          under: _under(other),
                          minHeight: 72,
                          onTap: () => _open(context, other),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
                        child: Wrap(
                          spacing: 32,
                          children: [
                            QuietAction('Another number of days', () => _backTo(context, daysPageName)),
                            QuietAction('Another place', () => _backTo(context, wherePageName)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Center(child: QuietAction('Make my own', () => makeOwnPlan(context))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
