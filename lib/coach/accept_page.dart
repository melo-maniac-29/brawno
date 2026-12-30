/// Accepting a trainer: who it is, exactly what they will see and can do, and three choices that
/// are off until turned on.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openAccept(BuildContext context, {String? code}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AcceptPage(code: code)));

/// What is shared from the start, without a choice.
const alwaysShared = 'Your plan, the days you change in it, and the workouts you finish from today.';

/// The three choices, in the words both pages use.
const choices = ['Earlier workouts', 'Body weight', 'Notes'];

class AcceptPage extends StatefulWidget {
  const AcceptPage({super.key, this.code});

  /// From a link or an invitation; typed in otherwise.
  final String? code;

  @override
  State<AcceptPage> createState() => _AcceptPageState();
}

class _AcceptPageState extends State<AcceptPage> {
  late final _code = TextEditingController(text: widget.code);
  Invitation? _from;
  var _shared = [false, false, false];
  var _busy = false;
  String? _failed;

  @override
  void initState() {
    super.initState();
    if (widget.code != null) WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() step) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      await step();
    } on Problem catch (p) {
      _failed = p.code == 'not_found' ? 'This code does not work. Ask for a new one.' : p.sentence;
    } on Object catch (e) {
      _failed = errorText(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _look() async {
    if (!await ensureSignedIn(context, 'So your trainer knows it is you.') || !mounted) return;
    if (!coaching!.online.adult) return setState(() => _failed = 'A trainer needs you to be 18 or older.');
    await _run(() async => _from = await coaching!.preview(_code.text.trim().toUpperCase()));
  }

  Future<void> _accept() => _run(() async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = _from!.name;
    await coaching!.accept(_from!.code, history: _shared[0], weight: _shared[1], notes: _shared[2]);
    showNote(messenger, '$name is your trainer now.');
    if (navigator.mounted) navigator.pop();
  });

  @override
  Widget build(BuildContext context) {
    final from = _from;
    return SubPage(
      top: const PageTop(back: true, title: 'Trainer'),
      child: from == null ? _ask(context) : _terms(context, from),
    );
  }

  Widget _failure(BuildContext context) => _failed == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Semantics(
            liveRegion: true,
            child: Text(_failed!, style: TextStyle(color: context.colors.hotText)),
          ),
        );

  Widget _ask(BuildContext context) => ListView(
    children: [
      const Say('Type the code your trainer gave you.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: TextField(
          controller: _code,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [LengthLimitingTextInputFormatter(10)],
          style: Theme.of(context).textTheme.headlineMedium,
          decoration: const InputDecoration(hintText: 'Code'),
          onChanged: (_) => setState(() => _failed = null),
          onSubmitted: (_) => _look(),
        ),
      ),
      _failure(context),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: MainButton('Continue', _busy || _code.text.trim().length < 10 ? null : _look),
      ),
    ],
  );

  Widget _terms(BuildContext context, Invitation from) {
    final dim = TextStyle(color: context.colors.dim);
    Widget words(String text) => Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text(text));
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Say('${from.name} wants to be your trainer.'),
        const SectionTitle('They will see'),
        words(alwaysShared),
        words('Their app keeps a copy of it on their phone. When coaching ends, it is told to erase it.'),
        const SectionTitle('They can'),
        words('Change your plan and coming days. You see what changed, and you can ask for it back.'),
        const SectionTitle('Also show them, if you like'),
        for (final (i, choice) in choices.indexed)
          SwitchRow(choice, value: _shared[i], onChanged: (on) => setState(() => _shared = [..._shared]..[i] = on)),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Text('You can change this or end it at any time, under You.', style: dim),
        ),
        _failure(context),
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: MainButton('Accept', _busy ? null : _accept)),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: SlantButton('Not now', () => Navigator.pop(context)),
        ),
      ],
    );
  }
}
