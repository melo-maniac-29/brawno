/// The sign-in page the app shows in place of the tabs until this phone has signed in once, and again
/// after signing out ([Online.locked]). There is no way past it; whoever has workouts can save them.
library;

import 'dart:async';

import 'package:fit_app/plans/plan_page.dart' show held;
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/progress/backup.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Routine;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/privacy_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Why signing in did not work, each with its own top of the page.
enum _Failed { offline, noAccount, noGoogle, ours, tooMany, other, tooYoung, barred }

class GatePage extends StatefulWidget {
  const GatePage({super.key});

  @override
  State<GatePage> createState() => _GatePageState();
}

class _GatePageState extends State<GatePage> {
  final _year = TextEditingController();
  int? _month;

  /// The Google token of a new account, waiting for the month of birth.
  String? _token;
  _Failed? _failed;
  var _closed = false, _busy = false, _workouts = false;

  /// The plan taken before signing in, to show that it is kept.
  String? _plan;

  /// The training days of the plan just made, with the names of their workouts.
  var _days = <(String, String)>[];

  /// Whether the phone has been looked at: until then nothing is said of what it holds.
  var _looked = false;

  Birth? get _birth => birthOf(_month, _year.text);

  /// The year the page last went on with by itself, so that it does so once.
  int? _went;

  @override
  void initState() {
    super.initState();
    _year.addListener(() {
      setState(() {});
      // Four digits of someone of age say all there is to ask: the page goes on by itself. A year that
      // would close the app is never sent without a tap.
      final born = _birth;
      if (_token == null || _busy || born == null || born.year == _went) return;
      if (DateTime.now().year - born.year <= 18) return;
      _went = born.year;
      unawaited(_born());
    });
    _looking;
    _look();
  }

  /// While the page says there is no internet it looks for it, and goes on by itself once it is
  /// back. Quietly: the page does not change until there is an answer.
  late final _looking = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_again()));

  Future<void> _again() async {
    if (_failed != _Failed.offline || _busy) return;
    try {
      await online!.api.nonce();
    } on Object {
      return;
    }
    if (mounted && _failed == _Failed.offline) await _google();
  }

  @override
  void dispose() {
    _looking.cancel();
    _year.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final has = (await presentData()).workouts > 0;
      // The plan's usual week, whatever the day it was made on: not what is left of this one.
      final week = (await store.weeks()).where((w) => w.active).firstOrNull;
      final plan = week?.name;
      final names = {for (final r in week == null ? const <Routine>[] : await store.routines()) r.id: r.name};
      if (mounted) {
        setState(() {
          _workouts = has;
          _plan = plan;
          _looked = true;
          _days = [
            for (final (i, id) in (week?.days ?? const []).indexed)
              if (names[id] case final name?) (weekdayNames[i % 7].substring(0, 3), name),
          ];
        });
      }
    } on Object {
      // The page works without knowing.
      if (mounted) setState(() => _looked = true);
    }
  }

  Future<void> _run(Future<void> Function() step) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _closed = false;
    });
    try {
      await step();
    } on Problem catch (p) {
      // A token that was refused is spent: Google is asked again.
      _token = null;
      _failed = switch (p.code) {
        'offline' => _Failed.offline,
        'internal' || 'bad_answer' || 'daily_limit' => _Failed.ours,
        'rate_limited' => _Failed.tooMany,
        'too_young' => _Failed.tooYoung,
        'barred' => _Failed.barred,
        _ => _Failed.other,
      };
    } on PlatformException catch (e) {
      _failed = switch (e.code) {
        'no_account' => _Failed.noAccount,
        'no_google' => _Failed.noGoogle,
        _ => _Failed.other,
      };
    } on Object catch (e) {
      debugPrint('sign-in: $e');
      _failed = _Failed.other;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _google() => _run(() async {
    final token = await online!.askGoogle();
    if (token == null) {
      _closed = true;
      return;
    }
    try {
      // Filled in before, if the first token was spent on the way.
      await online!.signIn(token, born: _birth);
      _failed = null;
    } on Problem catch (p) {
      if (p.code != 'birth_date_needed') rethrow;
      _failed = null;
      _token = token;
    }
  });

  Future<void> _born() async {
    final born = _birth!;
    final now = DateTime.now();
    // A typing mistake here would close the app for 30 days, so it is asked first. The service decides.
    if (now.year * 12 + now.month <= born.year * 12 + born.month + 16 * 12) {
      final right = await confirm(
        context,
        title: 'Born in ${bornIn(born)}?',
        body: 'Then we cannot make an account, and that cannot be changed for 30 days.',
        action: 'Yes, that is right',
        cancel: 'Change it',
        takes: false,
      );
      if (!right) return;
    }
    await _run(() => online!.signIn(_token!, born: born));
  }

  Future<void> _kept() => openSheet<void>(
    context,
    (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Headline('What does Brawno keep?', AppType.question, header: true),
          const _Point(
            'Your training stays on this phone.',
            'We cannot see your workouts or your weights, unless you choose to share them.',
          ),
          const _Point(
            'What we keep',
            'A number from Google, the month you turn 18, when you made the account and the last week you '
                'opened Brawno. Not your email. Not your name, unless you make a profile.',
          ),
          const _Point('Why an account?', 'To count how many people use Brawno, and how many come back each week.'),
          Center(
            child: QuietAction(
              'Privacy page',
              () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PrivacyPage())),
              centred: true,
            ),
          ),
          BigButton('Close', () => Navigator.pop(context)),
        ],
      ),
    ),
  );

  (String, String) get _words {
    final saved = _workouts ? 'Your workouts are' : 'Your plan is';
    return switch (_failed) {
      null when online!.signedOut => (
        'Signed out',
        'Your workouts are still on this phone, whichever account you use next.',
      ),
      null when _workouts => (
        'One step first',
        'You only do this once, then Brawno works without internet. Your workouts stay on this phone.',
      ),
      // Nothing was made here: someone who comes back.
      null when _plan == null => (
        'Welcome back',
        'Sign in with Google. You only do this once, then Brawno works without internet.',
      ),
      null => ('Keep your plan', 'Sign in with Google. You only do this once, then Brawno works without internet.'),
      _Failed.offline => ('No internet right now', 'Signing in needs it once. $saved saved on this phone.'),
      _Failed.noAccount => ('This phone has no Google account yet', 'Add one in the phone’s settings, then come back.'),
      _Failed.noGoogle => (
        'This phone cannot sign in with Google',
        'Brawno needs a Google account, so it cannot be used on this phone.',
      ),
      _Failed.ours => ('We cannot sign you in right now', 'That is our fault, not yours. $saved saved on this phone.'),
      _Failed.tooMany => ('That did not work', 'Too many tries at once. Wait a minute, then try again.'),
      _Failed.other => ('That did not work', 'Try once more. If it fails again, check the phone’s date and time.'),
      _Failed.tooYoung => (
        'Brawno is for 16 and over',
        'We cannot make an account for you. If the date was a mistake, you can try again in 30 days.',
      ),
      _Failed.barred => ('This account was closed', 'It broke the rules.'),
    };
  }

  /// The one main button, and what stands under it.
  List<Widget> get _actions {
    final save = online!.signedOut || _workouts
        ? QuietAction('Save my workouts to a file', () => attempt(context, shareBackup), centred: true)
        : null;
    final (main, also) = switch (_failed) {
      null => (_GoogleButton(_busy ? null : _google), null),
      _Failed.noAccount => (
        BigButton('Open settings', () => attempt(context, addGoogleAccount)),
        QuietAction('Try again', _google, centred: true),
      ),
      _Failed.tooYoung => (BigButton('Close', SystemNavigator.pop), null),
      _Failed.barred => (
        BigButton('Close', SystemNavigator.pop),
        QuietAction('Read the rules', () => attempt(context, () => openLink(rulesLink)), centred: true),
      ),
      _ => (BigButton('Try again', _busy ? null : _google), null),
    };
    return [main, ?also, ?save];
  }

  @override
  Widget build(BuildContext context) {
    final age = _token != null;
    return PopScope(
      canPop: !age && !_canGoBack,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          setState(() {
            _token = null;
            _failed = null;
          });
        }
      },
      child: Scaffold(body: SafeArea(bottom: false, child: age ? _agePage(context) : _page(context))),
    );
  }

  /// [head] scrolls; [foot] stays at the bottom, unless large words leave no room to hold it there.
  Widget _layout(BuildContext context, List<Widget> head, List<Widget> foot) {
    final follows = isBigText(context) || MediaQuery.sizeOf(context).height < 600;
    final below = pageFoot(Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: foot));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          // A new top of the page is shown from its start, also when the button was far down it.
          child: ListView(
            key: ValueKey((_failed, _token != null)),
            padding: EdgeInsets.zero,
            children: [...head, if (follows) below],
          ),
        ),
        if (!follows) below,
      ],
    );
  }

  Widget _top(String heading, [String? text]) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
    child: Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          // The one thing this page says, as large as the welcome before it.
          Headline(heading, footScrolls(context) ? AppType.question : AppType.welcome, header: true),
          if (text != null) Text(text, style: AppType.text),
        ],
      ),
    ),
  );

  /// A problem that can pass has the sign-in page behind it; a refused account has nothing.
  bool get _canGoBack => _failed != null && _failed != _Failed.tooYoung && _failed != _Failed.barred;

  Widget _page(BuildContext context) {
    // Until the phone has been looked at, nothing: the heading depends on what it holds.
    if (!_looked) return const SizedBox.expand();
    final (heading, text) = _words;
    return _layout(
      context,
      [
        if (_canGoBack) const PageHead() else const ExcludeSemantics(child: Brand()),
        _top(heading, text),
        // Nothing is kept for someone who gets no account.
        if (_plan case final plan? when _failed != _Failed.tooYoung && _failed != _Failed.barred) ...[
          ValueRow(held(plan), under: 'Saved on this phone'),
          // The week they just made, as Plans shows it.
          for (final (day, name) in _days)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: context.colors.line)),
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 64,
                    child: Text(day, style: AppType.small.copyWith(color: context.colors.dim)),
                  ),
                  Expanded(child: Text(name, style: AppType.list)),
                ],
              ),
            ),
        ],
      ],
      [
        if (_closed)
          Semantics(
            liveRegion: true,
            child: Text(
              'You closed Google’s window. Nothing was saved.',
              textAlign: TextAlign.center,
              style: AppType.text,
            ),
          ),
        ..._actions,
        if (_failed == null && !online!.signedOut)
          Center(child: QuietAction('What does Brawno keep?', _kept, centred: true)),
      ],
    );
  }

  Widget _agePage(BuildContext context) => _layout(
    context,
    [
      // The way back to the sign-in page, for a wrong account.
      const PageHead(),
      _top('When were you born?'),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: BirthFields(month: _month, year: _year, onMonth: (m) => setState(() => _month = m), autofocus: true),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: Text(
          'Brawno is for 16 and over. Only the month you turn 18 is kept.',
          style: AppType.small.copyWith(color: context.colors.dim),
        ),
      ),
    ],
    [
      BigButton('Continue', _busy || _birth == null ? null : _born),
      // The year is asked for by its field; only a month still missing is said.
      if (_year.text.length == 4)
        if (birthHint(_month, _year.text) case final hint?)
          Text(hint, textAlign: TextAlign.center, style: AppType.small),
    ],
  );
}

/// One of the things said of what is kept: its name and one line.
class _Point extends StatelessWidget {
  const _Point(this.name, this.under);
  final String name, under;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Padding(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name, style: AppType.weight(600, 17)),
          Text(under, style: AppType.small.copyWith(color: context.colors.dim)),
        ],
      ),
    ),
  );
}

/// Google's own button, as a picture from their sign-in assets, which their branding rules allow as it
/// is: not recoloured, not redrawn, its shape kept. developers.google.com/identity/branding-guidelines
class _GoogleButton extends StatelessWidget {
  const _GoogleButton(this.onPressed);
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: Semantics(
        // A node of its own: a screen reader's target is the button, not what is around it.
        container: true,
        button: true,
        label: 'Sign in with Google',
        excludeSemantics: true,
        onTap: onPressed,
        child: InkWell(
          onTap: onPressed,
          customBorder: const StadiumBorder(),
          child: Opacity(
            opacity: onPressed == null ? 0.5 : 1,
            child: ConstrainedBox(
              // The picture is 180 by 40; 252 by 56 is the size of the app's own main button.
              constraints: BoxConstraints(maxWidth: isBigText(context) ? 320 : 252),
              child: AspectRatio(
                aspectRatio: 4.5,
                child: Image.asset('assets/google/sign_in_${dark ? 'dark' : 'light'}.png'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
