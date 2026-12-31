/// Signing in, asked for only when something needs it.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/ui/page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// What is stored about someone who signs in, in one sentence.
const whatIsStored =
    'Brawno keeps Google’s number for you and the month you turn 18, not your email address or your name.';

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

  /// The month and year typed, or null if they are not yet a date.
  ({int year, int month})? get _birth {
    final year = int.tryParse(_year.text);
    if (_month == null || year == null || year < 1900 || year > DateTime.now().year) return null;
    return (year: year, month: _month!);
  }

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
    if (born == null) throw StateError('Choose the month, and type the year with four digits.');
    try {
      await online!.signIn(_token!, born: born);
    } on Problem catch (p) {
      // Its nonce ran out, or was used by a request whose answer was lost. Only a new token helps.
      if (p.code == 'bad_token') _token = null;
      rethrow;
    }
    if (mounted) Navigator.pop(context, true);
  });

  Future<void> _chooseMonth() async {
    final chosen = await choose(context, 'Month of birth', [
      for (final (i, name) in _months.indexed) (name, i + 1),
    ], current: _month);
    if (chosen != null && mounted) setState(() => _month = chosen);
  }

  static const _months = [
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
                    'Only the month you turn 18 is kept. You have to be 13 or older.',
                    style: TextStyle(color: c.dim),
                  ),
                  Labelled(
                    'Month',
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SlantButton(
                        _month == null ? 'Choose a month' : _months[_month! - 1],
                        _chooseMonth,
                        trailing: Icons.expand_more,
                      ),
                    ),
                  ),
                  Labelled(
                    'Year',
                    child: TextField(
                      controller: _year,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      decoration: const InputDecoration(hintText: 'Like 1990'),
                    ),
                  ),
                ],
                if (_failed != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(_failed!, style: TextStyle(color: c.hotText)),
                  ),
                const SizedBox(height: 8),
                MainButton(age ? 'Continue' : 'Continue with Google', _busy ? null : (age ? _born : _google)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
