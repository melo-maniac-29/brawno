/// "Your 2026", at the turn of the year: how many, and what got strongest. A page without something
/// true to say is left out.
library;

import 'package:fit_app/progress/look_back.dart' show usualText;
import 'package:fit_app/progress/series.dart' show bound;
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/team/company.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class YourYearPage extends StatefulWidget {
  const YourYearPage(this.review, {super.key, this.now = DateTime.now});
  final Review review;
  final DateTime Function() now;

  @override
  State<YourYearPage> createState() => _YourYearPageState();
}

class _YourYearPageState extends State<YourYearPage> {
  var _page = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Loader(
        load: () async => (
          grown: await grownOf(widget.review.year),
          usual: usualText(
            await countedWorkouts(DateTime(widget.review.year, 12, 31), from: DateTime(widget.review.year)),
          ),
        ),
        builder: (context, data) => _body(context, data.grown, data.usual),
      ),
    ),
  );

  Widget _body(BuildContext context, List<Grown> lifts, String? usual) {
    final review = widget.review;
    final grown = lifts.firstOrNull;
    final pages = [_howMany(context, usual), if (grown != null) _lift(context, grown, lifts.skip(1).take(2))];
    final at = _page.clamp(0, pages.length - 1);
    final last = at == pages.length - 1;
    void share(Shared shared) => openShare(
      context,
      () async => shared,
      // The picture of the whole year can say who it was most often with.
      company: shared is SharedYear ? () => mostOftenWith(DateTime(review.year), DateTime(review.year + 1)) : null,
    );
    final year = sharedReview(review, widget.now(), lift: grown == null ? null : grownLine(grown));
    final time = motion(context, 240);
    // Back goes to the page before.
    return PopScope(
      canPop: at == 0,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _page = at - 1);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            child: pages.length == 1
                ? const SizedBox(height: 8)
                : Semantics(
                    container: true,
                    label: 'Page ${at + 1} of ${pages.length}',
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                      child: Row(
                        spacing: 6,
                        children: [
                          for (var i = 0; i < pages.length; i++)
                            Expanded(
                              child: Container(height: 3, color: i <= at ? context.colors.ink : context.colors.line),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: time,
              layoutBuilder: (child, before) => Stack(fit: StackFit.expand, children: [...before, ?child]),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: AnimatedBuilder(
                  animation: animation,
                  builder: (context, child) =>
                      Transform.translate(offset: Offset(24 * (1 - animation.value), 0), child: child),
                  child: child,
                ),
              ),
              child: KeyedSubtree(key: ValueKey(at), child: pages[at]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
            child: BigButton(
              last ? 'Share my year' : 'Next',
              last ? () => share(year) : () => setState(() => _page = at + 1),
            ),
          ),
          Center(
            child: last
                ? QuietAction('Close', () => Navigator.of(context).pop(), centred: true)
                : QuietAction(
                    'Share this page',
                    // The first page alone: how many, without the lift.
                    () => share(at == 0 ? sharedReview(review, widget.now()) : sharedLift(grown!)),
                    centred: true,
                  ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _said(BuildContext context, List<Widget> words) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 48, 24, 16),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: words),
  );

  Widget _howMany(BuildContext context, String? usual) {
    final review = widget.review;
    final marks = YearMarksData.year(review.days, review.year, widget.now());
    final said = '${review.count == 1 ? 'workout' : 'workouts'}, in ${plural(review.weeksWith, 'week')}';
    return _said(context, [
      Text('Your ${review.year}', style: AppType.say.copyWith(color: context.colors.dim)),
      const SizedBox(height: 12),
      Semantics(
        label: '${review.count} $said',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Headline('${review.count}', AppType.count),
            const SizedBox(height: 12),
            Text(bound(said), style: AppType.say),
          ],
        ),
      ),
      const SizedBox(height: 40),
      Semantics(
        label: marks.spoken,
        excludeSemantics: true,
        child: YearMarks(marks.weeks, current: marks.current, height: 120),
      ),
      MarkLabels(marks, marksHeight: 120),
      const SizedBox(height: 16),
      Text(
        'One bar for each week, higher with more workouts.',
        style: AppType.small.copyWith(color: context.colors.dim),
      ),
      if (usual != null) ...[const SizedBox(height: 16), Text(usual, style: AppType.text)],
    ]);
  }

  Widget _lift(BuildContext context, Grown grown, Iterable<Grown> others) {
    final lift = sharedLift(grown);
    return _said(context, [
      Text(lift.exercise, style: AppType.say.copyWith(color: context.colors.dim)),
      const SizedBox(height: 12),
      Semantics(
        label: '${lift.now} ${lift.unit}. ${lift.then}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(
                TextSpan(
                  text: lift.now,
                  style: AppType.count.copyWith(color: context.colors.ink),
                  children: [TextSpan(text: '\u00a0${lift.unit}', style: AppType.say)],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(bound(lift.then), style: AppType.say),
          ],
        ),
      ),
      for (final other in others) ...[const SizedBox(height: 16), Text(grownLine(other), style: AppType.text)],
    ]);
  }
}
