/// "Your 2026", at the turn of the year: how many, and what got strongest. A page without something
/// true to say is left out.
library;

import 'package:fit_app/progress/look_back.dart' show usualText;
import 'package:fit_app/progress/year.dart';
import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/load.dart';
import 'package:fit_app/share/share_page.dart';
import 'package:fit_app/team/company.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/scene.dart';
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
    body: UnderStatusBar(
      Skies.night.sky,
      child: SafeArea(
        top: false,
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
          ColoredBox(
            color: Skies.night.sky,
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
                              child: Container(height: 3, color: i <= at ? AppColors.dark.hot : AppColors.dark.up2),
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
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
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

  /// The night sky, one star for each workout of the year, in a band that nothing is written on;
  /// then the hills. The words stand on the night above the hills, or on the ground below them.
  Widget _night(BuildContext context, List<Widget> words, {bool night = false}) {
    final high = MediaQuery.sizeOf(context).height;
    final said = Padding(
      padding: EdgeInsets.fromLTRB(24, 8, 24, night ? 96 : 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: words),
    );
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Scene(
            Time.night,
            stars: widget.review.count,
            hills: 0,
            child: SizedBox(height: high * (high < 600 ? 0.15 : 0.3)),
          ),
          Scene(Time.night, hills: 80, child: night ? said : const SizedBox(height: 96)),
          if (!night) said,
        ],
      ),
    );
  }

  Widget _howMany(BuildContext context, String? usual) {
    final review = widget.review;
    final said = '${review.count == 1 ? 'workout' : 'workouts'}, in ${plural(review.weeksWith, 'week')}';
    return _night(context, night: true, [
      Text('Your ${review.year}', style: AppType.say.copyWith(color: AppColors.dark.dim)),
      const SizedBox(height: 12),
      Semantics(
        label: '${review.count} $said',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Headline('${review.count}', AppType.time),
            const SizedBox(height: 12),
            Text(said, style: AppType.say),
          ],
        ),
      ),
      if (usual != null) ...[const SizedBox(height: 16), Text(usual, style: AppType.text)],
    ]);
  }

  Widget _lift(BuildContext context, Grown grown, Iterable<Grown> others) {
    final lift = sharedLift(grown);
    return _night(context, [
      Text(lift.exercise, style: AppType.say.copyWith(color: context.colors.dim)),
      const SizedBox(height: 12),
      Semantics(
        label: '${lift.now} ${lift.unit}. ${lift.then}',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Headline(lift.now, AppType.time),
            const SizedBox(height: 12),
            Text('${lift.unit}. ${lift.then}', style: AppType.say),
          ],
        ),
      ),
      for (final other in others) ...[const SizedBox(height: 16), Text(grownLine(other), style: AppType.text)],
    ]);
  }
}
