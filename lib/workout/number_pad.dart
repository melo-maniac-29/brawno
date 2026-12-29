import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/workout/amount.dart';
import 'package:material_ui/material_ui.dart';

/// Returns the chosen value and whether to advance to the next field.
class NumberPad extends StatefulWidget {
  const NumberPad(this.amount, this.old, this.number, {super.key});
  final Amount amount;
  final int? old;
  final int number;

  @override
  State<NumberPad> createState() => _NumberPadState();
}

class _NumberPadState extends State<NumberPad> {
  var _typed = '';
  int? _stepped;
  String? _error;

  void _press(String key) {
    final amount = widget.amount;
    final value = _typed.isEmpty ? _stepped : amount.parse(_typed);
    if (_typed.isNotEmpty && value == null && const ['OK', 'Next', '+', '−'].contains(key)) {
      setState(
        () => _error = switch (amount.field) {
          Field.reps => 'Enter 1 to 9999 reps.',
          Field.duration => 'Enter a positive time in seconds or as minutes:seconds, like 1:30.',
          _ => 'Enter a valid number in ${amount.unit}.',
        },
      );
      return;
    }
    if (key == 'OK' || key == 'Next') {
      Navigator.pop(context, (value, key == 'Next'));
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
    final amount = widget.amount;
    final large = isBigText(context);
    final value = _typed.isEmpty ? amount.text(_stepped ?? widget.old) : _typed;
    final extra = switch (amount.field) {
      Field.duration => [':'],
      Field.reps => <String>[],
      _ => ['.', ','],
    };
    final rows = [
      ['1', '2', '3', '−'],
      ['4', '5', '6', '+'],
      ['7', '8', '9', '⌫'],
      [...extra, '0', 'Next', 'OK'],
    ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            // The row being typed into may be behind this pad.
            Text(
              amount.exercise.name,
              maxLines: large ? null : 1,
              overflow: large ? null : TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim),
            ),
            Semantics(
              liveRegion: true,
              child: Text(
                'Set ${widget.number}, $value ${amount.unit}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (_error != null)
              Semantics(
                liveRegion: true,
                child: Text(_error!, style: TextStyle(color: context.colors.hotText)),
              ),
            for (final row in rows)
              Row(
                spacing: 8,
                children: [
                  for (final key in row)
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 56),
                          padding: EdgeInsets.zero,
                          backgroundColor: key == 'OK' ? context.colors.ink : context.colors.up2,
                          foregroundColor: key == 'OK' ? context.colors.bg : context.colors.ink,
                          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
                        ),
                        onPressed: () => _press(key),
                        child: key == '⌫'
                            ? const Icon(Icons.backspace_outlined, semanticLabel: 'Delete')
                            : FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  key,
                                  semanticsLabel: switch (key) {
                                    '−' => 'Less ${amount.unit}',
                                    '+' => 'More ${amount.unit}',
                                    '.' => 'Point',
                                    ',' => 'Comma',
                                    ':' => 'Colon',
                                    _ => null,
                                  },
                                ),
                              ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
