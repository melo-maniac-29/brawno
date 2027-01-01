/// The sign-in page the app shows in place of the tabs until this phone has signed in once, and again
/// after signing out ([Online.locked]). There is no way past it; whoever has workouts can save them.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/progress/backup.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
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

  Birth? get _birth => birthOf(_month, _year.text);

  @override
  void initState() {
    super.initState();
    _year.addListener(() => setState(() {}));
    _look();
  }

  @override
  void dispose() {
    _year.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    try {
      final has = (await presentData()).workouts > 0;
      if (mounted) setState(() => _workouts = has);
    } on Object {
      // The page works without knowing.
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
        title: 'Born in ${monthsOfYear[born.month - 1]} ${born.year}?',
        body: 'Then we cannot make an account, and that cannot be changed for 30 days.',
        action: 'Yes, that is right',
        cancel: 'Change it',
        takes: false,
      );
      if (!right) return;
    }
    await _run(() => online!.signIn(_token!, born: born));
  }

  Future<void> _why() => openSheet<void>(
    context,
    (context) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 12,
              children: [
                Headline('Why an account?', AppType.question, header: true),
                Text(
                  'One person makes Brawno. To know whether it is worth going on, they need to know how many '
                  'people use it. We count new accounts, and how many open the app each week. Nothing about what '
                  'you train.',
                  style: AppType.text,
                ),
              ],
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
        'Signed out.',
        'Your workouts are still on this phone, whichever account you use next.',
      ),
      null when _workouts => (
        'One step first.',
        'Sign in with Google once. After that Brawno works without internet. Your workouts stay on this phone.',
      ),
      null => ('Keep your plan.', 'Sign in with Google once. After that Brawno works without internet.'),
      _Failed.offline => ('No internet right now.', 'Signing in needs it once. $saved saved on this phone.'),
      _Failed.noAccount => (
        'This phone has no Google account yet.',
        'Add one in the phone’s settings, then come back.',
      ),
      _Failed.noGoogle => (
        'This phone cannot sign in with Google.',
        'Brawno needs a Google account, so it cannot be used on this phone.',
      ),
      _Failed.ours => ('We cannot sign you in right now.', 'That is our fault, not yours. $saved saved on this phone.'),
      _Failed.tooMany => ('That did not work.', 'Too many tries at once. Wait a minute, then try again.'),
      _Failed.other => ('That did not work.', 'Try once more. If it fails again, check the phone’s date and time.'),
      _Failed.tooYoung => (
        'Brawno is for 16 and over.',
        'We cannot make an account for you. If the date was a mistake, you can try again in 30 days.',
      ),
      _Failed.barred => ('This account was closed.', 'It broke the rules.'),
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
      canPop: !age,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _token = null);
      },
      child: Scaffold(body: SafeArea(child: age ? _agePage(context) : _page(context))),
    );
  }

  /// [head] scrolls; [foot] stays at the bottom, unless large words leave no room to hold it there.
  Widget _layout(BuildContext context, List<Widget> head, List<Widget> foot) {
    final follows = isBigText(context) || MediaQuery.sizeOf(context).height < 600;
    final below = Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: foot),
    );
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

  Widget _top(String heading, String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
    child: Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Headline(heading, AppType.question, header: true),
          Text(text, style: AppType.text),
        ],
      ),
    ),
  );

  Widget _page(BuildContext context) {
    final (heading, text) = _words;
    return _layout(
      context,
      [
        _top(heading, text),
        const _Kept(
          Icons.smartphone,
          'Your training stays on this phone.',
          'We cannot see your workouts or your weights, unless you choose to share them.',
        ),
        const _Kept(
          Icons.badge_outlined,
          'What we keep',
          'A number from Google, the month you turn 18, when you made the account and the last week you '
              'opened Brawno. Not your email. Not your name, unless you make a profile.',
        ),
        const _Kept(
          Icons.groups_outlined,
          'What it is for',
          'We count how many people use Brawno. Later you can add a backup in your own Google Drive.',
        ),
        Center(child: QuietAction('Why must I sign in?', _why, centred: true)),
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
      ],
    );
  }

  Widget _agePage(BuildContext context) => _layout(
    context,
    [
      _top('When were you born?', 'Brawno is for 16 and over, so we have to ask. Only the month you turn 18 is kept.'),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
        child: BirthFields(month: _month, year: _year, onMonth: (m) => setState(() => _month = m)),
      ),
    ],
    [
      BigButton('Continue', _busy || _birth == null ? null : _born),
      if (_birth == null)
        Text('Choose a month. Type the year, like 1990.', textAlign: TextAlign.center, style: AppType.small),
    ],
  );
}

/// One of the things said of what is kept: a disc, its name and one line.
class _Kept extends StatelessWidget {
  const _Kept(this.icon, this.name, this.under);
  final IconData icon;
  final String name, under;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            if (!isBigText(context))
              ExcludeSemantics(
                child: CircleAvatar(
                  radius: 22,
                  backgroundColor: c.up,
                  child: Icon(icon, color: c.ink),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: AppType.weight(600, 17)),
                  Text(under, style: AppType.small.copyWith(color: c.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
