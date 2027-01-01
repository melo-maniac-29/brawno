/// Your profile: name, handle, a line, town and up to five links.
library;

import 'dart:async';

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/rules.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/avatar_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _links = 5;

/// Pops true when saved, or waiting to be sent.
class EditProfilePage extends StatelessWidget {
  const EditProfilePage(this.profile, {super.key, this.why, this.draw = false});
  final Profile profile;
  final String? why;

  /// Opens at once on the drawing of the face.
  final bool draw;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: EditProfileForm(profile, why: why, draw: draw, first: profile.name.isEmpty),
    ),
  );
}

/// A username made from [name], as the service takes one: small letters, digits and underscores, begun
/// with a letter. Then two more with some of the account's [id], for a name someone else has.
List<String> handlesFrom(String name, String id) {
  var made = name.toLowerCase().replaceAll(RegExp('[^a-z0-9]+'), '_').replaceAll(RegExp(r'^[^a-z]+|_+$'), '');
  if (made.length > 20) made = made.substring(0, 20).replaceAll(RegExp(r'_+$'), '');
  final ends = [id.substring(0, 4), id.substring(4, 10)];
  // A name in other letters leaves nothing to make one from.
  return made.length < 3 ? [for (final end in ends) 'lifter_$end'] : [made, for (final end in ends) '${made}_$end'];
}

/// The fields of a profile. A [first] one asks only the name: the username is made from it, and the face
/// and the rest are offered on the profile afterwards. Saved, it calls [onSaved], or else pops true.
class EditProfileForm extends StatefulWidget {
  const EditProfileForm(this.profile, {super.key, this.why, this.first = false, this.draw = false, this.onSaved});
  final Profile profile;
  final String? why;
  final bool first, draw;
  final VoidCallback? onSaved;

  @override
  State<EditProfileForm> createState() => _EditProfileFormState();
}

class _EditProfileFormState extends State<EditProfileForm> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _handle = TextEditingController(text: widget.profile.handle);
  late final _line = TextEditingController(text: widget.profile.line);
  late final _town = TextEditingController(text: widget.profile.town);

  /// Shown without "https://", which saving puts back.
  late final _urls = [
    for (final url in widget.profile.links) TextEditingController(text: url.replaceFirst('https://', '')),
  ];

  /// Empty until one is drawn: everyone then sees the ready face of the account.
  late var _avatar = widget.profile.avatar;
  var _busy = false;
  var _leaving = false;
  String? _failed, _free;

  /// A first profile asks for a username only when none could be made from the name.
  var _askHandle = false;

  /// All that is typed and drawn, to know whether anything would be lost.
  String get _now => [
    for (final c in [_name, _handle, _line, _town, ..._urls]) c.text,
    _avatar,
  ].join('\n');
  late final String _before;

  @override
  void initState() {
    super.initState();
    _before = _now;
    for (final c in [_name, _handle, _line, _town, ..._urls]) {
      c.addListener(_typed);
    }
    if (widget.draw) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _picture() : null);
  }

  void _typed() => setState(() {});

  Future<void> _leave() async {
    final sure = await confirm(context, title: 'Leave without saving?', action: 'Leave', cancel: 'Keep editing');
    if (!sure || !mounted) return;
    setState(() => _leaving = true);
    Navigator.pop(context);
  }

  Future<void> _picture() async {
    final chosen = await Navigator.push(
      context,
      MaterialPageRoute<String>(builder: (_) => AvatarPage(_avatar.isEmpty ? readyFace(widget.profile.id) : _avatar)),
    );
    if (chosen != null && mounted) setState(() => _avatar = chosen);
  }

  final _gone = <TextEditingController>[];

  @override
  void dispose() {
    for (final c in [_name, _handle, _line, _town, ..._urls, ..._gone]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A handle close to the one taken that nobody has, or null when none of a few is free.
  Future<String?> _near(String handle) async {
    final names = _name.text.trim().toLowerCase().split(RegExp('[^a-z]+')).where((w) => w.isNotEmpty).toList();
    for (final end in [if (names.length > 1) '_${names.last[0]}', '2', '_lifts']) {
      final one = '$handle$end';
      try {
        await online!.ask((api) => api.profile(one));
      } on Problem catch (p) {
        if (p.code == 'not_found') return one;
        return null;
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
      _free = null;
    });
    final made = widget.first && !_askHandle;
    final handles = made ? handlesFrom(_name.text, widget.profile.id) : [_handle.text.trim()];
    var handle = handles.first;
    final messenger = ScaffoldMessenger.of(context);
    try {
      Sent? sent;
      for (handle in handles) {
        try {
          sent = await online!.change(
            'Change your profile',
            'PUT',
            '/v1/me/profile',
            // Never onto whoever signed in since the page was opened.
            account: widget.profile.id,
            body: {
              // Left out, the service keeps the one there is.
              if (_avatar.isNotEmpty) 'avatar': _avatar,
              'name': _name.text.trim(),
              'handle': handle.isEmpty ? null : handle,
              'line': _line.text.trim(),
              'town': _town.text.trim(),
              'links': [
                for (final url in _urls.map((c) => c.text.trim()))
                  // Typed without it, as addresses usually are.
                  if (url.isNotEmpty) {'url': url.contains('://') ? url : 'https://$url'},
              ],
            },
          );
          break;
        } on Problem catch (p) {
          // One made from the name that someone has: the next one.
          if (p.code != 'handle_taken' || handle == handles.last) rethrow;
        }
      }
      // An older service takes the rest and drops the picture: say that it is not saved.
      if (sent == Sent.now && _avatar.isNotEmpty && _avatar != widget.profile.avatar) {
        try {
          final kept = await online!.ask((api) => api.me());
          if (kept.profile.avatar != _avatar) {
            showNote(messenger, 'Saved, but not the picture. That is not possible right now.');
          }
        } on Problem {
          // Saved all the same, and nothing is known of the picture.
        }
      }
      if (!mounted) return;
      if (widget.onSaved case final saved?) {
        saved();
      } else {
        Navigator.pop(context, true);
      }
    } on Object catch (e) {
      final taken = e is Problem && e.code == 'handle_taken';
      final free = taken ? await _near(handle) : null;
      if (mounted) {
        setState(() {
          // The one made from the name was not taken by the service: now it is asked for.
          if (made && e is Problem && const {'handle_taken', 'bad_request'}.contains(e.code)) {
            _askHandle = true;
            _handle.text = handles.first;
          }
          _failed = taken ? '@$handle is taken. Try another.' : errorText(e);
          _free = free;
          _busy = false;
        });
      }
    }
  }

  /// A field on a hairline, its name small over it.
  Widget _field(
    String label,
    TextEditingController controller,
    int longest, {
    TextInputType? keyboard,
    String? hint,
    TextCapitalization capitals = TextCapitalization.sentences,
    String? before,
    bool counted = false,
    Widget? after,
    bool named = true,
    bool focused = false,
  }) {
    final c = context.colors;
    UnderlineInputBorder under(Color colour, [double width = 1]) => UnderlineInputBorder(
      borderSide: BorderSide(color: colour, width: width),
    );
    final field = TextField(
      controller: controller,
      autofocus: focused,
      style: AppType.text,
      keyboardType: keyboard,
      textCapitalization: capitals,
      autocorrect: keyboard == null,
      inputFormatters: [LengthLimitingTextInputFormatter(longest)],
      // Said near the end only.
      maxLength: counted ? longest : null,
      buildCounter: counted
          ? (context, {required currentLength, required isFocused, maxLength}) =>
                currentLength < longest - 20 ? null : Text('$currentLength of $longest')
          : null,
      decoration: InputDecoration(
        filled: false,
        isDense: true,
        contentPadding: const EdgeInsets.only(top: 6, bottom: 14),
        border: under(c.line),
        enabledBorder: under(c.line),
        focusedBorder: under(c.ink, 2),
        hintText: hint,
        prefixText: before,
        suffixIcon: after,
        suffixIconConstraints: const BoxConstraints(),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (named)
            ExcludeSemantics(
              child: Text(label, style: AppType.small.copyWith(color: c.dim)),
            ),
          Semantics(label: label, child: field),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dim = AppType.small.copyWith(color: c.dim);
    final first = widget.first;
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHead(),
        Expanded(
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            children: [
              Headline(first ? 'What is your name?' : 'Your profile', AppType.question, header: true),
              if (widget.why != null) Text(widget.why!, style: dim),
              if (!first)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Wrap(
                    spacing: 16,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      GestureDetector(
                        onTap: _picture,
                        excludeFromSemantics: true,
                        child: pictureOf(_avatar, widget.profile.id, 72),
                      ),
                      PillButton('Change face', _picture),
                    ],
                  ),
                ),
              _field('Name', _name, 50, capitals: TextCapitalization.words, focused: first),
              if (!first || _askHandle) _field('Username', _handle, 30, keyboard: TextInputType.url, before: '@'),
              // A new one is told what it is for.
              if (first && _askHandle) Text('Friends find you by it.', style: dim),
              if (_failed != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Semantics(liveRegion: true, child: Text(_failed!)),
                ),
              if (_free case final free?)
                Align(
                  alignment: Alignment.centerLeft,
                  child: QuietAction(
                    'Take @$free, it is free',
                    () => setState(() {
                      _handle.text = free;
                      _failed = _free = null;
                    }),
                  ),
                ),
              const SizedBox(height: 8),
              if (!first) ...[
                _field('A line about you', _line, 160, hint: 'Mornings, mostly legs.', counted: true),
                _field('Town', _town, 60, capitals: TextCapitalization.words, hint: 'If you like'),
                if (_urls.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 22),
                    child: Text('Links', style: dim),
                  ),
                for (final (i, url) in _urls.indexed)
                  _field(
                    'Link ${i + 1}',
                    url,
                    200,
                    keyboard: TextInputType.url,
                    hint: 'https://',
                    named: false,
                    // The field goes at once; its controller with the page.
                    after: QuietAction(
                      'Take out',
                      () => setState(() => _gone.add(_urls.removeAt(i))),
                      says: 'Take out link ${i + 1}',
                    ),
                  ),
                if (_urls.length < _links)
                  AddLinkRow(() => setState(() => _urls.add(TextEditingController()..addListener(_typed)))),
                const SizedBox(height: 16),
              ],
              Text(
                first
                    ? 'Anyone can see your name. Nothing of your training is shown until you choose to.'
                    : 'Anyone can see what is on this page. Your training only as you choose.',
                style: dim,
              ),
              // With large words it scrolls, so that the fields keep their room.
              if (isBigText(context)) const RulesLine('Saving'),
            ],
          ),
        ),
        if (!isBigText(context)) const Padding(padding: EdgeInsets.fromLTRB(24, 8, 24, 4), child: RulesLine('Saving')),
        pageFoot(BigButton('Save', _busy ? null : _save)),
      ],
    );
    return PopScope(
      canPop: _leaving || _now == _before,
      onPopInvokedWithResult: (popped, _) => popped ? null : unawaited(_leave()),
      child: column,
    );
  }
}

/// "Add a link", a row of its own with a plus at its end.
class AddLinkRow extends StatelessWidget {
  const AddLinkRow(this.onTap, {super.key});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.colors.line)),
        ),
        child: Row(
          children: [
            Expanded(child: Text('Add a link', style: AppType.list)),
            Glyph(Glyphs.plus, size: 20, color: context.colors.dim),
          ],
        ),
      ),
    ),
  );
}
