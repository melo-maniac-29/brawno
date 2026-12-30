/// Whom you follow, and whom you have blocked.
library;

import 'dart:async';

import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, required this.blocked});

  /// The blocked, instead of the followed.
  final bool blocked;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  final _people = <Person>[];
  String? _next, _failed;
  var _complete = false;
  var _loading = false;

  /// Whose list this is.
  var _of = online!.accountId;

  @override
  void initState() {
    super.initState();
    online!.addListener(_check);
  }

  @override
  void dispose() {
    online!.removeListener(_check);
    super.dispose();
  }

  /// Another account has another list.
  void _check() {
    if (online!.accountId == _of) return;
    setState(() {
      _of = online!.accountId;
      _people.clear();
      _next = _failed = null;
      _complete = _loading = false;
    });
  }

  Future<void> _more() async {
    if (_loading || _complete) return;
    _loading = true;
    _failed = null;
    final asked = _of;
    try {
      final page = await online!.ask(
        (api) => widget.blocked ? api.blocks(cursor: _next) : api.following(cursor: _next),
      );
      if (asked != _of) return;
      _people.addAll(page.items);
      _next = page.next;
      _complete = page.next == null;
    } on Object catch (e) {
      if (asked != _of) return;
      _failed = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _undo(Person person) async {
    final path = widget.blocked ? '/v1/blocks/${person.id}' : '/v1/follows/${person.id}';
    final label = '${widget.blocked ? 'Unblock' : 'Unfollow'} ${person.name}';
    if (await send(context, label, 'DELETE', path) && mounted) setState(() => _people.remove(person));
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: PageTop(back: true, title: widget.blocked ? 'Blocked' : 'Following'),
    child: ListView.builder(
      itemCount: _people.length + 1,
      // Not the list's own context: a row that asks it for colours misses a change of theme.
      itemBuilder: (_, i) {
        if (i < _people.length) return _row(_people[i]);
        if (_failed case final reason?) return ErrorNote(reason, () => setState(() => unawaited(_more())));
        if (!_complete) {
          if (!_loading) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _more() : null);
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Loading…', style: TextStyle(color: context.colors.dim)),
          );
        }
        if (_people.isNotEmpty) return const SizedBox(height: 24);
        return Say(widget.blocked ? 'You have not blocked anyone.' : 'You do not follow anyone yet.');
      },
    ),
  );

  Widget _row(Person person) {
    final handle = person.handle;
    final name = person.name.isEmpty ? 'Someone' : person.name;
    return Ruled(
      onTap: widget.blocked || handle == null
          ? null
          : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PersonPage(handle))),
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            Text(handle == null ? name : '$name, @$handle'),
            SlantButton(
              widget.blocked ? 'Unblock' : 'Unfollow',
              () => _undo(person),
              semanticLabel: '${widget.blocked ? 'Unblock' : 'Unfollow'} $name',
              small: true,
            ),
          ],
        ),
      ),
    );
  }
}
