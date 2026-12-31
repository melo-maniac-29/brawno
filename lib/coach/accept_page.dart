/// Accepting a trainer: who it is, exactly what they will see and can do, and three choices that
/// are off until turned on.
library;

import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

Future<void> openAccept(BuildContext context, {String? code}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AcceptPage(code: code)));

/// What is shared from the start, without a choice.
const alwaysShared =
    'Your name and profile, your plan, the days you change in it, and the workouts you finish from today.';

/// The three choices, in the words both pages use.
const choices = ['Earlier workouts', 'Body weight', 'Notes'];

/// The choice [i] as the screen reader says it: what [name] then sees.
String choiceSays(int i, String name) => [
  'Earlier workouts, so $name sees the workouts from before too',
  'Body weight, so $name sees your body weight',
  'Notes, so $name sees your notes',
][i];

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
    if (!coaching!.online.adult) return setState(() => _failed = 'Trainers are for people of 18 and over.');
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
    // Where large words leave little room, the buttons come at the end of what they answer, so
    // that nothing is agreed to unseen.
    final after = from != null && isBigText(context) && MediaQuery.sizeOf(context).height < 640;
    final buttons = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: from == null
            ? [BigButton('Continue', _busy || _code.text.trim().length < 10 ? null : _look)]
            : [
                BigButton('Yes, be my trainer', _busy ? null : _accept),
                Center(child: QuietAction('Not now', () => Navigator.pop(context), centred: true)),
              ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(child: from == null ? _ask(context) : _terms(context, from, after ? buttons : null)),
          ],
        ),
      ),
      // The button stays at the bottom, and every sentence scrolls above it.
      bottomNavigationBar: after ? null : SafeArea(child: buttons),
    );
  }

  Widget _failure(BuildContext context) => _failed == null
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Semantics(
            liveRegion: true,
            child: Text(_failed!, style: AppType.text.copyWith(color: context.colors.hotText)),
          ),
        );

  Widget _ask(BuildContext context) => ListView(
    children: [
      const PageTitle('Your trainer’s code'),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text('Type the code your trainer gave you.', style: AppType.text),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: TextField(
          controller: _code,
          autocorrect: false,
          textCapitalization: TextCapitalization.characters,
          // A code is often written in groups.
          inputFormatters: [FilteringTextInputFormatter.deny(' '), LengthLimitingTextInputFormatter(10)],
          style: Theme.of(context).textTheme.headlineMedium,
          decoration: const InputDecoration(hintText: 'Code'),
          onChanged: (_) => setState(() => _failed = null),
          onSubmitted: (_) => _look(),
        ),
      ),
      _failure(context),
    ],
  );

  Widget _terms(BuildContext context, Invitation from, Widget? last) {
    Widget words(String text, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(text, style: style ?? AppType.text),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        PageTitle('${from.name} wants to be your trainer'),
        SectionTitle('${from.name} sees'),
        words(alwaysShared),
        words('Their app keeps a copy of it on their phone. When coaching ends, it is told to erase it.'),
        SectionTitle('${from.name} can'),
        words('Change your plan and coming days. You see each change and can ask for the old one back.'),
        words(
          'You can end it at any time. Then ${from.name}’s copy is deleted, on their phone when it is next connected.',
          style: AppType.weight(700, 16),
        ),
        const SectionTitle('Also show, if you like'),
        for (final (i, choice) in choices.indexed)
          SwitchRow(
            choice,
            says: choiceSays(i, from.name),
            value: _shared[i],
            onChanged: (on) => setState(() => _shared = [..._shared]..[i] = on),
          ),
        _failure(context),
        ?last,
      ],
    );
  }
}
