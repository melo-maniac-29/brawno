import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

class RestDock extends StatelessWidget {
  const RestDock(this.rest, this.left, {super.key});
  final Rest rest;
  final Duration left;

  @override
  Widget build(BuildContext context) {
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    return ColoredBox(
      color: context.colors.up,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LinearProgressIndicator(value: (left.inMilliseconds / (rest.fullS * 1000)).clamp(0.0, 1.0)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          formatClock(shown),
                          semanticsLabel: '${shown.inSeconds} seconds of rest left',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Rest', style: Theme.of(context).textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
                for (final (label, seconds) in [('−15', -15), ('+15', 15)])
                  SizedBox(
                    width: 56,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        padding: EdgeInsets.zero,
                        backgroundColor: context.colors.up2,
                        foregroundColor: context.colors.ink,
                        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
                      ),
                      onPressed: () => live.changeRest(seconds),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(label, semanticsLabel: seconds < 0 ? '15 seconds less' : '15 seconds more'),
                      ),
                    ),
                  ),
                Expanded(child: TextAction('Skip', live.skipRest, end: true)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
