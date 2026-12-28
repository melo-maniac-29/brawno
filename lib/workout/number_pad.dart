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
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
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
          const SizedBox(height: 16),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                spacing: 4,
                children: [
                  for (final key in row)
                    Expanded(
                      child: key.isEmpty
                          ? const SizedBox()
                          : SizedBox(
                              height: MediaQuery.textScalerOf(context).scale(56).clamp(56, 80),
                              child: SideButton(
                                key,
                                () => _press(key),
                                large: true,
                                icon: key == '⌫' ? Icons.backspace_outlined : null,
                                semanticLabel: switch (key) {
                                  '⌫' => 'Delete',
                                  '.' => 'Point',
                                  ',' => 'Comma',
                                  ':' => 'Colon',
                                  _ => null,
                                },
                              ),
                            ),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          MainButton('OK', () => Navigator.pop(context, _typed)),
        ],
      ),
    );
  }
}
