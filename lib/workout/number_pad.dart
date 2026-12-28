import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:material_ui/material_ui.dart';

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
