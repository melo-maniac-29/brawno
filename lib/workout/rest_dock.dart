import 'package:fit_app/progress/records.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

/// The dock while resting: the giant time left, and the curves of the logo emptying with it.
class RestDock extends StatelessWidget {
  const RestDock(this.rest, this.left, {super.key});
  final Rest rest;
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final fraction = (left.inMilliseconds / (rest.fullS * 1000)).clamp(0.0, 1.0);
    final next = live.current;
    final done = live.workout?.exercises.expand((e) => [for (final s in e.sets) (e.exercise, s)]);
    final last = done?.where((d) => d.$2.id == rest.afterSet).firstOrNull;

    Widget less(String label, String spoken, int seconds) =>
        SizedBox(width: 64, child: SideButton(label, () => live.changeRest(seconds), semanticLabel: spoken));

    return ColoredBox(
      color: c.up,
      child: Stack(
        children: [
          Positioned(
            right: -8,
            top: 64,
            height: 144,
            child: TweenAnimationBuilder(
              tween: Tween(end: fraction),
              // With reduced motion the curves jump instead of sliding.
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(seconds: 1),
              builder: (_, part, _) => Bowls(part, tail: 64),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Rest', style: text.titleSmall)),
                    TextAction('Undo set', () => live.undo(rest.afterSet), end: true),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Semantics(
                    label: '${shown.inSeconds} seconds of rest left',
                    excludeSemantics: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(formatClock(shown), textScaler: TextScaler.noScaling, style: text.displayLarge),
                    ),
                  ),
                ),
                if (last != null) RecordLine(last.$1, last.$2, padding: const EdgeInsets.only(bottom: 8)),
                if (next != null)
                  MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.5,
                    child: Text.rich(
                      TextSpan(
                        text: 'Next: ${next.$2 == 0 ? '${next.$1.exercise.name}, ' : ''}set ${next.$2 + 1}, ',
                        children: [
                          TextSpan(
                            text: describeValues(next.$1.exercise, next.$1.sets[next.$2].values, units: true),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyLarge,
                    ),
                  ),
                const SizedBox(height: 24),
                // Three buttons in a row: very large text would push the last one out.
                MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 4,
                      children: [
                        less('−15', '15 seconds less', -15),
                        less('+15', '15 seconds more', 15),
                        Expanded(child: MainButton('Start next set', live.skipRest)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
