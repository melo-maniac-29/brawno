/// The sheet a note is written on, for a finished workout or an exercise of the running one.
library;

import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Gives the text to save, a null text to clear it, or nothing when it was only closed. "Clear" is
/// there with [clear]; [hint] says what one might write.
Future<({String? text})?> showNoteSheet(
  BuildContext context,
  String note, {
  String? hint,
  int? maxLength,
  bool clear = false,
}) => openSheet<({String? text})>(context, (_) => _Note(note, hint, maxLength, clear));

class _Note extends StatefulWidget {
  const _Note(this.note, this.hint, this.maxLength, this.clear);
  final String note;
  final String? hint;
  final int? maxLength;
  final bool clear;

  @override
  State<_Note> createState() => _NoteState();
}

class _NoteState extends State<_Note> {
  late final _text = TextEditingController(text: widget.note);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(top: 24, bottom: 8 + MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Headline('Note', AppType.sheet, header: true)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _text,
            autofocus: true,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [if (widget.maxLength case final most?) LengthLimitingTextInputFormatter(most)],
            decoration: InputDecoration(semanticCounterText: 'Note', hintText: widget.hint, hintMaxLines: 3),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: BigButton('Save', () => Navigator.pop(context, (text: _text.text))),
        ),
        if (widget.clear) Center(child: QuietAction('Clear', () => Navigator.pop(context, (text: null)))),
      ],
    ),
  );
}
