/// Your profile: name, handle, a line, town and up to five links.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/avatar_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _links = 5;

/// Pops true when saved, or waiting to be sent.
class EditProfilePage extends StatefulWidget {
  const EditProfilePage(this.profile, {super.key, this.why});
  final Profile profile;
  final String? why;

  @override
  State<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends State<EditProfilePage> {
  late final _name = TextEditingController(text: widget.profile.name);
  late final _handle = TextEditingController(text: widget.profile.handle);
  late final _line = TextEditingController(text: widget.profile.line);
  late final _town = TextEditingController(text: widget.profile.town);
  late final _urls = [
    for (final url in widget.profile.links) TextEditingController(text: url),
    if (widget.profile.links.isEmpty) TextEditingController(),
  ];
  late var _avatar = widget.profile.avatar;
  var _busy = false;
  String? _failed;

  Future<void> _picture() async {
    final chosen = await Navigator.push(context, MaterialPageRoute<String>(builder: (_) => AvatarPage(_avatar)));
    if (chosen != null && mounted) setState(() => _avatar = chosen);
  }

  @override
  void dispose() {
    for (final c in [_name, _handle, _line, _town, ..._urls]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      final handle = _handle.text.trim();
      await online!.change(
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
      if (mounted) Navigator.pop(context, true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _failed = errorText(e);
          _busy = false;
        });
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller,
    int longest, {
    TextInputType? keyboard,
    String? hint,
    TextCapitalization capitals = TextCapitalization.sentences,
  }) => Labelled(
    label,
    child: TextField(
      controller: controller,
      keyboardType: keyboard,
      textCapitalization: capitals,
      autocorrect: keyboard == null,
      inputFormatters: [LengthLimitingTextInputFormatter(longest)],
      decoration: InputDecoration(hintText: hint),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            const PageTop(back: true, title: 'Your profile'),
            Expanded(
              child: ListView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                children: [
                  Text(widget.why ?? 'Anyone can see this.', style: TextStyle(color: c.dim)),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Wrap(
                      spacing: 16,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        GestureDetector(
                          onTap: _picture,
                          excludeFromSemantics: true,
                          child: _avatar.isEmpty
                              ? Initials(widget.profile.name, size: 112)
                              : FacePicture(_avatar, size: 112),
                        ),
                        QuietAction('Another picture', _picture),
                      ],
                    ),
                  ),
                  _field('Name', _name, 50, capitals: TextCapitalization.words),
                  _field('Handle', _handle, 30, keyboard: TextInputType.url, hint: 'Like asha_lifts'),
                  _field('A line about you (optional)', _line, 160),
                  _field('Town (optional)', _town, 60, capitals: TextCapitalization.words),
                  for (final (i, url) in _urls.indexed)
                    _field('Link ${i + 1} (optional)', url, 200, keyboard: TextInputType.url, hint: 'https://'),
                  if (_urls.length < _links)
                    TextAction('Add a link', () => setState(() => _urls.add(TextEditingController())), icon: Icons.add),
                ],
              ),
            ),
            if (_failed != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                child: Semantics(
                  liveRegion: true,
                  child: Text(_failed!, style: TextStyle(color: c.hotText)),
                ),
              ),
            Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 16), child: MainButton('Save', _busy ? null : _save)),
          ],
        ),
      ),
    );
  }
}
