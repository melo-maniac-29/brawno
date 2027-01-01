/// Signing in, asked for only when something needs it.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What is stored about someone who signs in, in one sentence.
const whatIsStored = 'Brawno keeps an ID from Google, the month you turn 18 and the weeks you used it. Not your email.';

/// A month and year of birth.
typedef Birth = ({int year, int month});

/// What was chosen and typed, or null while it is not a date.
Birth? birthOf(int? month, String typed) {
  final year = int.tryParse(typed);
  if (month == null || year == null || year < 1900 || year > DateTime.now().year) return null;
  return (year: year, month: month);
}

const monthsOfYear = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// The month, chosen from the twelve names, and the year, typed.
class BirthFields extends StatelessWidget {
  const BirthFields({super.key, required this.month, required this.year, required this.onMonth});
  final int? month;
  final TextEditingController year;
  final ValueChanged<int> onMonth;

  Future<void> _choose(BuildContext context) async {
    final chosen = await choose(context, 'Month of birth', [
      for (final (i, name) in monthsOfYear.indexed) (name, i + 1),
    ], current: month);
    if (chosen != null && context.mounted) onMonth(chosen);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final line = BorderSide(color: c.line);
    final chosen = Semantics(
      button: true,
      label: 'Month, ${month == null ? 'none chosen' : monthsOfYear[month! - 1]}',
      excludeSemantics: true,
      onTap: () => _choose(context),
      child: InkWell(
        onTap: () => _choose(context),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          decoration: BoxDecoration(border: Border(bottom: line)),
          child: Row(
            spacing: 8,
            children: [
              Expanded(child: Text(month == null ? 'Choose a month' : monthsOfYear[month! - 1], style: AppType.text)),
              Glyph(Glyphs.down, size: 16, color: c.dim),
            ],
          ),
        ),
      ),
    );
    Widget named(String label, Widget field) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: Text(label, style: AppType.small.copyWith(color: c.dim)),
        ),
        field,
      ],
    );
    final monthField = named('Month', chosen);
    final yearField = named(
      'Year',
      Semantics(
        label: 'Year',
        child: TextField(
          controller: year,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
          style: AppType.text,
          decoration: InputDecoration(
            hintText: 'Like 1990',
            filled: false,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: UnderlineInputBorder(borderSide: line),
            enabledBorder: UnderlineInputBorder(borderSide: line),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: c.ink, width: 2)),
          ),
        ),
      ),
    );
    // Large words leave no room side by side.
    return isBigText(context)
        ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [monthField, yearField])
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              Expanded(child: monthField),
              Expanded(child: yearField),
            ],
          );
  }
}

/// True when signed in, asking to if need be. [why] says what it is for.
Future<bool> ensureSignedIn(BuildContext context, String why, {String title = 'Sign in'}) async {
  if (online!.signedIn) return true;
  return await openSheet<bool>(context, (_) => _SignIn(why, title)) ?? false;
}

class _SignIn extends StatefulWidget {
  const _SignIn(this.why, this.title);
  final String why, title;

  @override
  State<_SignIn> createState() => _SignInState();
}

class _SignInState extends State<_SignIn> {
  final _year = TextEditingController();
  int? _month;

  /// The Google token of a new account, waiting for the birth date.
  String? _token;
  var _busy = false;
  String? _failed;

  @override
  void dispose() {
    _year.dispose();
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
    } on Object catch (e) {
      _failed = errorText(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  Birth? get _birth => birthOf(_month, _year.text);

  Future<void> _google() => _run(() async {
    final token = await online!.askGoogle();
    if (token == null) return;
    try {
      // Filled in before, if the first token was spent on the way.
      await online!.signIn(token, born: _birth);
    } on Problem catch (p) {
      if (p.code != 'birth_date_needed') rethrow;
      _token = token;
      return;
    }
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> _born() => _run(() async {
    final born = _birth;
    if (born == null) throw StateError('Choose a month. Type the year, like 1990.');
    try {
      await online!.signIn(_token!, born: born);
    } on Problem catch (p) {
      // Its nonce ran out, or was used by a request whose answer was lost. Only a new token helps.
      if (p.code == 'bad_token') _token = null;
      rethrow;
    }
    if (mounted) Navigator.pop(context, true);
  });

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final age = _token != null;
    return SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle(age ? 'When were you born?' : widget.title, about: age ? null : widget.why),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                if (!age)
                  Text(whatIsStored, style: TextStyle(color: c.dim))
                else ...[
                  Text(
                    'Brawno is for 16 and over. Only the month you turn 18 is kept.',
                    style: TextStyle(color: c.dim),
                  ),
                  BirthFields(month: _month, year: _year, onMonth: (m) => setState(() => _month = m)),
                ],
                if (_failed != null) Semantics(liveRegion: true, child: Text(_failed!)),
                const SizedBox(height: 8),
                BigButton(age ? 'Continue' : 'Continue with Google', _busy ? null : (age ? _born : _google)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
