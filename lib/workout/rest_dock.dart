import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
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
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final shown = Duration(seconds: (left.inMilliseconds / 1000).ceil());
    // Drawn smaller, never cut, when there is no room beside the buttons.
    final time = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        spacing: 8,
        children: [
          Text(
            formatClock(shown),
            semanticsLabel: '${shown.inSeconds} seconds of rest left',
            style: text.headlineLarge!.copyWith(fontSize: 34),
          ),
          Text('rest', style: text.bodyMedium!.copyWith(color: c.dim)),
        ],
      ),
    );
    final buttons = [
      SlantButton('−15', () => live.changeRest(-15), small: true, semanticLabel: '15 seconds less'),
      SlantButton('+15', () => live.changeRest(15), small: true, semanticLabel: '15 seconds more'),
      SlantButton('Skip', live.skipRest, small: true, chosen: true),
    ];
    return ColoredBox(
      color: c.up,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: (left.inMilliseconds / (rest.fullS * 1000)).clamp(0.0, 1.0),
            color: c.hot,
            backgroundColor: Colors.transparent,
            minHeight: 4,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: isBigText(context)
                // Large words: the time on its own line, the buttons under it.
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(padding: const EdgeInsets.only(left: 12), child: time),
                      Wrap(children: buttons),
                    ],
                  )
                : Row(
                    children: [
                      Expanded(
                        child: Padding(padding: const EdgeInsets.only(left: 12), child: time),
                      ),
                      ...buttons,
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
