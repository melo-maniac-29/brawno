import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/workout/set_dock.dart';
import 'package:material_ui/material_ui.dart';

/// The dock while resting: coral that drains with the time left.
class RestDock extends StatelessWidget {
  const RestDock(this.rest, this.left, {super.key});
  final Rest rest;
  final Duration left;

  @override
  Widget build(BuildContext context) {
    // The same colours in both themes: dark writing on coral.
    final ink = AppColors.light.ink;
    final text = Theme.of(context).textTheme;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    final fraction = (left.inMilliseconds / (rest.fullS * 1000)).clamp(0.0, 1.0);
    final next = live.current;

    Widget button(String label, String spoken, VoidCallback onTap, {bool main = false}) => Semantics(
      button: true,
      label: spoken,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: main ? ink : ink.withAlpha(0x1f),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 58, minWidth: 62),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.4,
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: main
                        ? text.titleMedium!.copyWith(color: AppColors.light.up, fontWeight: FontWeight.w700)
                        : text.labelLarge!.copyWith(color: ink),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return ColoredBox(
      color: AppColors.light.pale,
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedFractionallySizedBox(
              // With reduced motion the coral jumps instead of sliding.
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(seconds: 1),
              alignment: Alignment.centerLeft,
              widthFactor: fraction,
              heightFactor: 1,
              child: ColoredBox(color: AppColors.light.hot),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: ink),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Rest',
                          style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => live.undo(rest.afterSet),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: EdgeInsets.zero,
                          foregroundColor: ink,
                          textStyle: text.labelLarge,
                        ),
                        child: const Text('Undo set'),
                      ),
                    ],
                  ),
                  Semantics(
                    label: '${shown.inSeconds} seconds of rest left',
                    excludeSemantics: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        formatClock(shown),
                        textScaler: TextScaler.noScaling,
                        style: text.displayLarge!.copyWith(color: ink),
                      ),
                    ),
                  ),
                  if (next != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: MediaQuery.withClampedTextScaling(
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
                          style: text.titleMedium!.copyWith(color: ink, fontWeight: FontWeight.w400),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      button('−15', '15 seconds less', () => live.changeRest(-15)),
                      const SizedBox(width: 8),
                      button('+15', '15 seconds more', () => live.changeRest(15)),
                      const SizedBox(width: 8),
                      Expanded(child: button('Start next set', 'Start next set', live.skipRest, main: true)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
