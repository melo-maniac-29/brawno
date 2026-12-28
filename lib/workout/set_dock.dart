import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

const _metresPerMile = 1609.344;

enum Field { weight, reps, duration, distance }

/// Whether weight is carried along a distance or held for a time.
bool _isLoaded(Exercise e) =>
    (e.kind == Kind.duration || e.kind == Kind.distanceDuration) &&
    RegExp('carry|carries|sled|pinch|with load', caseSensitive: false).hasMatch(e.name);

/// What is logged for an exercise, in the order shown.
List<Field> fieldsFor(Exercise e) => [
  if (_isLoaded(e)) Field.weight,
  ...switch (e.kind) {
    Kind.weightReps || Kind.bodyweightAdded || Kind.bodyweightAssisted => const [Field.weight, Field.reps],
    Kind.bodyweightReps => const [Field.reps],
    Kind.duration => const [Field.duration],
    Kind.distanceDuration => const [Field.distance, Field.duration],
  },
];

/// One field of one exercise in the chosen units.
class Amount {
  Amount(this.exercise, this.field);
  final Exercise exercise;
  final Field field;

  /// Carries are short, so they stay in metres.
  bool get _metres => _isLoaded(exercise);
  bool get _pounds => settings.value.pounds;
  bool get _miles => settings.value.miles;

  String get unit => switch (field) {
    Field.weight => switch (exercise.kind) {
      Kind.bodyweightAdded => '${_pounds ? 'lb' : 'kg'} added',
      Kind.bodyweightAssisted => '${_pounds ? 'lb' : 'kg'} help',
      _ => _pounds ? 'lb' : 'kg',
    },
    Field.reps => 'reps',
    Field.duration => 'time',
    Field.distance =>
      _metres
          ? 'm'
          : _miles
          ? 'mi'
          : 'km',
  };

  int? of(Values v) => switch (field) {
    Field.weight => v.weightGrams,
    Field.reps => v.reps,
    Field.duration => v.durationS,
    Field.distance => v.distanceM,
  };

  Values put(Values v, int? n) => Values(
    weightGrams: field == Field.weight ? n : v.weightGrams,
    reps: field == Field.reps ? n : v.reps,
    durationS: field == Field.duration ? n : v.durationS,
    distanceM: field == Field.distance ? n : v.distanceM,
  );

  double get _metresPerUnit => _metres
      ? 1
      : _miles
      ? _metresPerMile
      : 1000;

  /// The number only; a dash when there is none.
  String text(int? n) => n == null
      ? '–'
      : switch (field) {
          Field.weight => formatWeight(n, pounds: _pounds),
          Field.reps => '$n',
          Field.duration => formatClock(Duration(seconds: n)),
          Field.distance => (n / _metresPerUnit).toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), ''),
        };

  /// One press of minus ([by] -1) or plus (1).
  int step(int? n, int by) {
    switch (field) {
      case Field.weight:
        final gramsPerUnit = _pounds ? 453.59237 : 1000.0;
        final changed = (n ?? 0) / gramsPerUnit + by * (_pounds ? 5 : 2.5);
        // Shown with two decimals, so keep the number that is shown.
        return ((changed * 100).round() / 100 * gramsPerUnit).round().clamp(0, 1000000);
      case Field.reps:
        return ((n ?? 0) + by).clamp(1, 9999);
      case Field.duration:
        return ((n ?? 0) + by * 5).clamp(1, 86400);
      case Field.distance:
        return ((n ?? 0) + by * (_metres ? 10 : _metresPerUnit / 10)).round().clamp(0, 1000000);
    }
  }

  /// The stored number for what was typed, or null to keep the old one.
  int? parse(String typed) {
    final text = typed.trim().replaceAll(',', '.');
    switch (field) {
      case Field.weight:
        return parseWeight(text, pounds: _pounds);
      case Field.reps:
        final n = RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null;
        return n != null && n >= 1 && n <= 9999 ? n : null;
      case Field.duration:
        final match = RegExp(r'^(?:(\d{1,3}):([0-5]?\d)|(\d{1,5}))$').firstMatch(text);
        if (match == null) return null;
        final seconds = match[3] != null ? int.parse(match[3]!) : int.parse(match[1]!) * 60 + int.parse(match[2]!);
        return seconds >= 1 && seconds <= 86400 ? seconds : null;
      case Field.distance:
        if (!RegExp(r'^(\d+\.?\d*|\.\d+)$').hasMatch(text)) return null;
        final metres = double.parse(text) * _metresPerUnit;
        return metres <= 1000000 ? metres.round() : null;
    }
  }
}

/// A set in a few characters: `22.5 × 10`, `0:45`, `400 m, 1:30`.
/// With [units], weights say which: `22.5 kg × 10`.
String describeValues(Exercise e, Values? v, {bool units = false}) {
  if (v == null) return '–';
  final parts = [
    for (final field in fieldsFor(e))
      if (Amount(e, field) case final a when a.of(v) != null) (a, a.text(a.of(v))),
  ];
  if (parts.isEmpty) return '–';
  final text = StringBuffer();
  for (final (i, (a, number)) in parts.indexed) {
    if (i > 0) text.write(a.field == Field.reps ? ' × ' : ', ');
    final unit = switch (a.field) {
      Field.weight when units => ' ${a.unit}',
      Field.distance => ' ${a.unit}',
      Field.reps when parts.length == 1 => ' reps',
      _ => '',
    };
    text.write('$number$unit');
  }
  return '$text';
}

/// Swallows taps for a moment after appearing, so the second tap of a double
/// tap does not press whatever took the place of the first button.
class Settle extends StatefulWidget {
  const Settle({super.key, required this.child});
  final Widget child;

  static const time = Duration(milliseconds: 350);

  @override
  State<Settle> createState() => _SettleState();
}

class _SettleState extends State<Settle> {
  late final Timer _timer = Timer(Settle.time, () => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AbsorbPointer(absorbing: _timer.isActive, child: widget.child);
}

/// The panel at the bottom of the live page.
class DockPanel extends StatelessWidget {
  const DockPanel({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.up,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 18), child: child),
    );
  }
}

/// The current set: its numbers, steppers and Done.
class SetDock extends StatelessWidget {
  const SetDock(this.exercise, this.index, {super.key});
  final WorkoutExercise exercise;
  final int index;

  @override
  Widget build(BuildContext context) {
    final set = exercise.sets[index];
    final done = set.doneAtMs != null;
    final text = Theme.of(context).textTheme;
    final fields = fieldsFor(exercise.exercise);
    return DockPanel(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text('Set ${index + 1} of ${exercise.sets.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
              if (done) Text('Editing a finished set', style: text.bodyMedium!.copyWith(color: context.colors.dim)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (i, field) in fields.indexed) ...[
                  if (i > 0) SizedBox(width: fields.length > 2 ? 10 : 18),
                  Expanded(child: _Stepper(Amount(exercise.exercise, field), set)),
                ],
              ],
            ),
          ),
          // A change is saved as it is made; this button only moves on.
          MainButton(done ? 'Save change' : 'Done', () => done ? live.stopEditing() : live.complete(set.id)),
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper(this.amount, this.set);
  final Amount amount;
  final WorkoutSet set;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final value = amount.text(amount.of(set.values));

    Widget button(String sign, String label, int by, BorderRadius radius) => Expanded(
      child: Semantics(
        button: true,
        label: '$label ${amount.unit}',
        excludeSemantics: true,
        onTap: () => _step(by),
        child: Material(
          color: c.line,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: () => _step(by),
            child: SizedBox(
              height: 52,
              child: Center(
                child: Text(sign, textScaler: TextScaler.noScaling, style: text.headlineMedium),
              ),
            ),
          ),
        ),
      ),
    );

    const corner = Radius.circular(12);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: '$value ${amount.unit}, type a number',
          excludeSemantics: true,
          onTap: () => _type(context),
          child: InkWell(
            onTap: () => _type(context),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                // Already very large; growing it further only makes the dock taller.
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Builder(
                    builder: (context) => Text.rich(
                      TextSpan(
                        text: value,
                        style: text.displayMedium,
                        children: [
                          TextSpan(
                            text: ' ${amount.unit}',
                            style: text.bodyLarge!.copyWith(
                              color: c.dim,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0,
                            ),
                          ),
                        ],
                      ),
                      textScaler: MediaQuery.textScalerOf(context),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          children: [
            button('−', 'Less', -1, const BorderRadius.horizontal(left: corner)),
            const SizedBox(width: 2),
            button('+', 'More', 1, const BorderRadius.horizontal(right: corner)),
          ],
        ),
      ],
    );
  }

  void _step(int by) => live.setValues(set.id, (v) => amount.put(v, amount.step(amount.of(v), by)));

  Future<void> _type(BuildContext context) async {
    final typed = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => NumberPad(amount, amount.of(set.values)),
    );
    final number = typed == null ? null : amount.parse(typed);
    if (number != null) await live.setValues(set.id, (v) => amount.put(v, number));
  }
}

/// Our own number pad. Returns what was typed.
class NumberPad extends StatefulWidget {
  const NumberPad(this.amount, this.old, {super.key});
  final Amount amount;
  final int? old;

  @override
  State<NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<NumberPad> {
  var _typed = '';

  /// Times take a colon, counts take nothing, the rest a point or comma.
  List<String> get _extra => switch (widget.amount.field) {
    Field.duration => const [':', ''],
    Field.reps => const ['', ''],
    _ => const ['.', ','],
  };

  void _press(String key) => setState(() {
    if (key == '⌫') {
      if (_typed.isNotEmpty) _typed = _typed.substring(0, _typed.length - 1);
    } else if (_typed.length < 7) {
      _typed += key;
    }
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final [left, comma] = _extra;
    final rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      [left, '0', if (comma.isNotEmpty) comma, '⌫'],
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                '${_typed.isEmpty ? widget.amount.text(widget.old) : _typed} ${widget.amount.unit}',
                style: text.headlineLarge!.copyWith(color: _typed.isEmpty ? c.dim : c.ink),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (final row in rows)
            Row(
              children: [
                for (final key in row)
                  Expanded(
                    child: key.isEmpty
                        ? const SizedBox()
                        : Padding(
                            padding: const EdgeInsets.all(2),
                            child: Semantics(
                              button: true,
                              label: switch (key) {
                                '⌫' => 'Delete',
                                '.' => 'Point',
                                ',' => 'Comma',
                                ':' => 'Colon',
                                _ => key,
                              },
                              excludeSemantics: true,
                              onTap: () => _press(key),
                              child: Material(
                                color: c.line,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  onTap: () => _press(key),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(minHeight: 52),
                                    child: Center(heightFactor: 1, child: Text(key, style: text.titleLarge)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          MainButton('OK', () => Navigator.pop(context, _typed)),
        ],
      ),
    );
  }
}
