/// The pad for typing a number: it says for which exercise and set.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:material_ui/material_ui.dart';

/// Where a comma is what stands between a number and its parts.
const _commas = {'cs', 'da', 'de', 'es', 'fi', 'fr', 'id', 'it', 'nb', 'nl', 'pl', 'pt', 'ru', 'sv', 'tr', 'uk', 'vi'};

/// The point of the person's own language.
String decimalPoint(BuildContext context) =>
    _commas.contains(View.of(context).platformDispatcher.locale.languageCode) ? ',' : '.';

/// One key of a pad. An empty one is a gap.
class PadKey extends StatelessWidget {
  const PadKey(this.value, this.onPressed, {super.key, this.says});
  final String value;
  final VoidCallback? onPressed;

  /// Read out instead of [value], for a key that is a sign.
  final String? says;

  @override
  Widget build(BuildContext context) {
    if (value.isEmpty) return const SizedBox();
    final c = context.colors;
    final ok = value == 'OK';
    final button = FilledButton(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 60),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        backgroundColor: ok ? c.ink : c.up2,
        foregroundColor: ok ? c.bg : c.ink,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
        textStyle: AppType.weight(750, 20),
        elevation: 0,
      ),
      onPressed: onPressed,
      child: value == '⌫' ? Glyph(Glyphs.erase, color: c.ink) : FittedBox(fit: BoxFit.scaleDown, child: Text(value)),
    );
    if (says == null) return button;
    return Semantics(
      container: true,
      button: true,
      label: says,
      excludeSemantics: true,
      onTap: onPressed,
      child: button,
    );
  }
}

/// Returns the chosen number, or null to keep the old one.
class NumberPad extends StatefulWidget {
  const NumberPad(this.amount, this.old, {super.key, this.title = '', this.about});
  final Amount amount;
  final int? old;
  final String title;

  /// Instead of the title, when the first weight is chosen.
  final Widget? about;

  @override
  State<NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<NumberPad> {
  var _typed = '';
  int? _stepped;
  String? _error;

  /// Whether the steps to choose from are open.
  var _choosing = false;

  Future<void> _choose(int grams) async {
    final exercise = widget.amount.exercise.id;
    final steps = {...settings.value.weightSteps, exercise: grams};
    await attempt(context, () => changeSettings(settings.value.change(weightSteps: steps)));
    if (mounted) setState(() => _choosing = false);
  }

  /// Under the weight: the steps of plus and minus, for where the usual ones do not fit.
  Widget _steps(BuildContext context, int weight) {
    final c = context.colors;
    final pounds = settings.value.pounds;
    final unit = weightUnit(pounds: pounds);
    final gramsPerUnit = pounds ? gramsPerPound : 1000.0;
    // The one in use: the chosen one, or what plus adds to this weight.
    final chosen = settings.value.weightSteps[widget.amount.exercise.id];
    final inUse = formatWeight(chosen ?? widget.amount.step(weight, 1) - weight, pounds: pounds);
    if (!_choosing) {
      return Align(
        alignment: Alignment.centerLeft,
        child: QuietAction('Steps of $inUse $unit', () => setState(() => _choosing = true)),
      );
    }
    final columns = isBigText(context) || MediaQuery.sizeOf(context).width < 360 ? 3 : 6;
    final choices = pounds ? const [1, 2.5, 5, 10, 15, 20] : const [1, 2, 2.5, 5, 7, 10];
    Widget choice(num step) {
      final grams = (step * gramsPerUnit).round();
      final says = formatWeight(grams, pounds: pounds);
      final on = says == inUse;
      return Semantics(
        container: true,
        button: true,
        selected: on,
        label: 'Steps of $says $unit',
        excludeSemantics: true,
        onTap: () => _choose(grams),
        child: FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            backgroundColor: on ? c.ink : c.up2,
            foregroundColor: on ? c.bg : c.ink,
            shape: const SlantBorder(),
            textStyle: AppType.weight(800, 17).copyWith(fontStyle: FontStyle.italic),
            elevation: 0,
          ),
          onPressed: () => _choose(grams),
          child: Text(says),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text('Steps for this exercise', style: AppType.text.copyWith(color: c.dim)),
        for (var from = 0; from < choices.length; from += columns)
          Row(
            spacing: 4,
            children: [for (final step in choices.skip(from).take(columns)) Expanded(child: choice(step))],
          ),
      ],
    );
  }

  void _press(String key) {
    final amount = widget.amount;
    final value = _typed.isEmpty ? _stepped : amount.parse(_typed);
    if (_typed.isNotEmpty && value == null && const ['OK', '+', '−'].contains(key)) {
      setState(
        () => _error = switch (amount.field) {
          Field.reps => 'Enter 1 to 9999 reps.',
          Field.duration => 'Enter a positive time in seconds or as minutes:seconds, like 1:30.',
          _ => 'Enter a valid number in ${amount.unit}.',
        },
      );
      return;
    }
    if (key == 'OK') {
      Navigator.pop(context, value);
      return;
    }
    setState(() {
      _error = null;
      if (key == '+' || key == '−') {
        _stepped = amount.step(value ?? widget.old, key == '+' ? 1 : -1);
        _typed = '';
      } else if (key == '⌫') {
        if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
      } else if (_typed.length < 7) {
        _typed += key;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final amount = widget.amount;
    final large = isBigText(context);
    final shown = _stepped ?? widget.old;
    final number = _typed.isNotEmpty
        ? _typed
        : shown == null
        ? '0'
        : amount.text(shown);
    final unit = amount.field == Field.duration ? '' : amount.unit;
    final point = decimalPoint(context);
    final extra = switch (amount.field) {
      Field.duration => ':',
      Field.reps => '',
      _ => point,
    };
    final rows = [
      ['1', '2', '3', '−'],
      ['4', '5', '6', '+'],
      ['7', '8', '9', '⌫'],
      [extra, '0', 'OK'],
    ];
    String? says(String key) => switch (key) {
      '−' => 'Less ${amount.unit}',
      '+' => 'More ${amount.unit}',
      '⌫' => 'Delete',
      '.' => 'Point',
      ',' => 'Comma',
      ':' => 'Colon',
      _ => null,
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.4,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.about ?? Text(widget.title, style: AppType.text.copyWith(color: c.dim)),
            const SizedBox(height: 4),
            Semantics(
              container: true,
              liveRegion: true,
              label: '$number $unit'.trim(),
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                spacing: 8,
                children: [
                  Flexible(
                    child: Lean(
                      number,
                      AppType.number(
                        number.length,
                        large: large,
                      ).copyWith(color: _typed.isEmpty && widget.old == null && _stepped == null ? c.dim : null),
                    ),
                  ),
                  if (unit.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(unit, style: AppType.weight(600, 18).copyWith(color: c.dim)),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: AppType.text.copyWith(color: c.hotText)),
              ),
            if (amount.field == Field.weight && widget.about == null) ...[
              const SizedBox(height: 8),
              _steps(context, (_typed.isEmpty ? shown : amount.parse(_typed)) ?? 0),
            ],
            const SizedBox(height: 12),
            for (final row in rows) ...[
              Row(
                spacing: 8,
                children: [
                  for (final k in row)
                    Expanded(
                      // OK is two keys wide.
                      flex: k == 'OK' ? 2 : 1,
                      child: PadKey(k, () => _press(k), says: says(k)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}
