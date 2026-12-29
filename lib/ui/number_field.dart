import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A number typed by hand. Anything that is not a valid number keeps the value
/// from before, and leaving the field shows that value again.
class NumberField extends StatefulWidget {
  const NumberField({
    super.key,
    required this.value,
    required this.format,
    required this.parse,
    required this.onChanged,
    required this.decoration,
    this.keyboard = const TextInputType.numberWithOptions(decimal: true),
    this.textAlign = TextAlign.start,
    this.style,
    this.autofocus = false,
  });

  final int? value;
  final String Function(int) format;
  final int? Function(String) parse;
  final ValueChanged<int?> onChanged;
  final InputDecoration decoration;
  final TextInputType keyboard;
  final TextAlign textAlign;
  final TextStyle? style;
  final bool autofocus;

  @override
  State<NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<NumberField> {
  late final _text = TextEditingController(text: _shown(widget.value));
  final _focus = FocusNode();

  /// The value from before the current typing.
  late int? _kept = widget.value;

  String _shown(int? value) => value == null ? '' : widget.format(value);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) {
        _kept = widget.value;
        _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
      } else {
        _text.text = _shown(widget.value);
      }
    });
  }

  @override
  void didUpdateWidget(NumberField old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && _text.text != _shown(widget.value)) _text.text = _shown(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _text,
    focusNode: _focus,
    autofocus: widget.autofocus,
    keyboardType: widget.keyboard,
    textAlign: widget.textAlign,
    style: widget.style,
    inputFormatters: [LengthLimitingTextInputFormatter(8)],
    decoration: widget.decoration,
    // Text shown rounded must not overwrite the exact value it came from.
    onChanged: (text) => widget.onChanged(text == _shown(_kept) ? _kept : widget.parse(text) ?? _kept),
  );
}
