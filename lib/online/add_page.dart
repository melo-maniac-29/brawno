/// Adding someone: my code for them to read, or their handle or a code typed here. Nobody is found by
/// name, and nothing is suggested.
library;

import 'dart:async';
import 'dart:math';

import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/meet_page.dart';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/qr.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/team/join_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// What was typed or pasted: a handle, a code, or either.
({String? handle, String? team, String? meet, String? trainer}) readTyped(String typed) {
  var text = typed.trim();
  // A whole link names what it is.
  // Pasted, a link makes nobody a friend at once: what follows a "#" is not read.
  final link = RegExp(r'(?:/u/|brawno://u/)([A-Za-z0-9_]+)/?(?:\?[^#]*)?(?:#.*)?$').firstMatch(text);
  final join = RegExp(r'(?:/t/|brawno://join/)([0-9A-Za-z]+)/?$').firstMatch(text);
  final coach = RegExp(r'brawno://coach/([0-9A-Za-z]+)/?$').firstMatch(text);
  final planned = RegExp(r'(?:/w/|brawno://w/)([0-9A-Za-z]+)/?$').firstMatch(text);
  if (link != null) text = '@${link[1]}';
  if (planned != null) return (handle: null, team: null, meet: planned[1]!.toUpperCase(), trainer: null);
  if (join != null) return (handle: null, team: join[1]!.toUpperCase(), meet: null, trainer: null);
  if (coach != null) return (handle: null, team: null, meet: null, trainer: coach[1]!.toUpperCase());
  final handle = text.replaceFirst('@', '').toLowerCase();
  // The letters of codes: none that is read as another.
  final code = text.toUpperCase().replaceAll(' ', '');
  bool is_(int length) => RegExp('^[2-9A-HJKMNP-Z]{$length}\$').hasMatch(code);
  return (
    handle: RegExp(r'^[a-z][a-z0-9_]{2,29}$').hasMatch(handle) ? handle : null,
    team: is_(8) ? code : null,
    meet: is_(9) ? code : null,

    trainer: is_(10) ? code : null,
  );
}

class AddPage extends StatefulWidget {
  const AddPage({super.key});

  @override
  State<AddPage> createState() => _AddPageState();
}

class _AddPageState extends State<AddPage> {
  final _typed = TextEditingController();
  var _busy = false;

  /// Why nothing was opened: the bold words, and the rest.
  (String, String)? _failed;

  /// My handle, once known. None where there is none yet.
  String? _handle;
  var _asked = false;

  @override
  void initState() {
    super.initState();
    _typed.addListener(() => setState(() => _failed = null));
    _who();
  }

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  Future<void> _who() async {
    var me = keptProfile(online!);
    try {
      me = (await online!.ask((api) => api.me())).profile;
    } on Problem {
      // What was last heard will do.
    }
    if (!mounted) return;
    setState(() {
      _handle = me?.handle;
      _asked = me != null;
    });
  }

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

  Future<void> _choose() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const ProfilePage()));
    if (mounted) await _who();
  }

  Future<void> _find() async {
    if (_busy) return;
    final (:handle, team: code, :meet, :trainer) = readTyped(_typed.text);
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      if (handle != null) {
        try {
          await online!.ask((api) => api.profile(handle));
          if (mounted) _open(PersonPage(handle));
          return;
        } on Problem catch (p) {
          // Perhaps it was a code.
          if (p.code != 'not_found') rethrow;
        }
      }
      if (!mounted) return;
      // Looked up here: eight letters may as well be a handle typed wrongly.
      if (code != null && team != null && online!.adult) {
        if (!await readyForTeam(context) || !mounted) return;
        try {
          final preview = await team!.look(code: code);
          if (mounted) _open(JoinPage(preview, code: code));
          return;
        } on Problem catch (p) {
          if (p.code != 'not_found') rethrow;
        }
        if (!mounted) return;
      }
      if (meet != null && meets != null && team != null && online!.adult) {
        if (!await readyForTeam(context) || !mounted) return;
        try {
          final found = await meets!.look(meet);
          if (mounted) _open(MeetPage.looked(found, code: meet));
          return;
        } on Problem catch (p) {
          if (p.code != 'not_found') rethrow;
        }
        if (!mounted) return;
      }
      if (trainer != null && coaching != null) return await openAccept(context, code: trainer);
      _failed = ('Nothing found.', ' Check what you typed.');
    } on Object catch (e) {
      _failed = ('', errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _foot(Widget button) => pageFoot(button);

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: context.colors.dim);
    final shown = online!.adult && _asked;
    final mine = shown ? _handle : null;
    final unnamed = shown && _handle == null;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 16),
                children: [
                  const PageTitle('Add a friend'),
                  // With a code of one's own the code is the page, and one line under it says what to do.
                  if (mine == null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                      child: Text(
                        online!.adult
                            ? 'When a friend reads your code, you are friends.'
                            : 'Follow people to use their plans.',
                        style: AppType.text,
                      ),
                    ),
                  // Under 18 nobody else sees a profile, so there is no code of one's own.
                  if (mine case final handle?)
                    Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 24), child: MyCode(handle))
                  else if (unnamed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                      child: Text('Choose a username to get your own code.', style: dim),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 4,
                      children: [
                        Labelled(
                          'Or type theirs',
                          child: TextField(
                            controller: _typed,
                            autocorrect: false,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => _find(),
                            decoration: const InputDecoration(hintText: 'Username or code'),
                          ),
                        ),
                        if (_failed case (final what, final then))
                          Semantics(
                            liveRegion: true,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(text: what, style: AppType.weight(600, 14)),
                                  TextSpan(text: then),
                                ],
                              ),
                              style: AppType.small,
                            ),
                          )
                        else
                          Text('Also a code for a workout or from a trainer.', style: AppType.small.merge(dim)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // One button: what is typed is looked for; with nothing typed, one's own is given.
            if (_typed.text.trim().isNotEmpty)
              _foot(BigButton('Find', _busy ? null : _find))
            else if (mine case final handle?)
              _foot(BigButton('Send my link', () => attempt(context, () => shareText(profileLink(handle)))))
            else if (unnamed)
              _foot(BigButton('Choose a username', _choose)),
          ],
        ),
      ),
    );
  }
}

/// My code, large, with my username and one line that says what to do with it. Whoever reads it within
/// ten minutes is a friend at once; without internet it is the plain code, by which they ask.
class MyCode extends StatefulWidget {
  const MyCode(this.handle, {super.key});
  final String handle;

  @override
  State<MyCode> createState() => _MyCodeState();
}

class _MyCodeState extends State<MyCode> {
  String? _code;
  var _asked = false;

  /// A code works for ten minutes, so the one on the page is always good for five more.
  late final _again = Timer.periodic(const Duration(minutes: 5), (_) => _newCode());

  @override
  void initState() {
    super.initState();
    _again;
    _newCode();
  }

  @override
  void dispose() {
    _again.cancel();
    super.dispose();
  }

  Future<void> _newCode() async {
    String? code;
    try {
      code = await online!.ask((api) => api.friendCode());
    } on Problem {
      // No internet, or no answer: the plain code, by which they ask.
    }
    if (mounted) {
      setState(() {
        _code = code;
        _asked = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final link = profileLink(widget.handle);
    return Column(
      spacing: 4,
      children: [
        QrBox(_code == null ? link : '$link#$_code', size: min(MediaQuery.sizeOf(context).width - 48, 320)),
        const SizedBox(height: 4),
        Text('@${widget.handle}', textAlign: TextAlign.center, style: AppType.weight(600, 19)),
        // Without a friend code, said in the same place so that nothing below moves.
        Text(
          _asked && _code == null
              ? 'With this code they ask, and you accept.'
              : 'Let a friend scan this. You’re friends right away.',
          textAlign: TextAlign.center,
          style: TextStyle(color: context.colors.dim),
        ),
      ],
    );
  }
}
