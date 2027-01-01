/// People: what waits for me, my friends and whether they train today, and the lists of whom I follow,
/// who follows me and whom I have blocked. No suggestions and no search by name.
library;

import 'dart:async';
import 'dart:convert';

import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/online/foot_scroll.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/online/edit_profile_page.dart';
import 'package:fit_app/online/profile_page.dart' show keptProfile, refreshAccount;
import 'package:fit_app/meet/make_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/rows.dart';
import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/add_page.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/team/session.dart';
import 'package:fit_app/meet/friends_week_page.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

/// Pages of friends read, to put those who train today first: 100 friends.
const _friendPages = 5;

/// How long a new follower waits under "For you", and how many at most.
const _newFor = Duration(days: 7);
const _newAtMost = 4;

/// "Trains today", "Trains today, done" or "Rests today"; null where their week is not there to see.
String? todayOf(Map<String, dynamic>? week, DateTime now) {
  if (week == null || week['of'] != dateText(weekStart(now))) return null;
  final today = (week['days'] as List)[now.weekday - 1] as Map?;
  if (today == null) return _rests;
  // The workout by its name, where they show it.
  final name = today['name'] as String? ?? '';
  final done = (today['done'] as int) > 0;
  if (name.isEmpty) return done ? 'Trains today, done' : 'Trains today';
  return done ? '$name, done' : '$name today';
}

/// Whether their week shows a workout today.
bool trainsToday(Person p, DateTime now) => (todayOf(p.week, now) ?? _rests) != _rests;

const _rests = 'Rests today';

/// Who trains today first, then by name.
List<Person> inOrder(List<Person> friends, DateTime now) {
  int rank(Person p) => trainsToday(p, now) ? 0 : 1;
  return [...friends]..sort((a, b) {
    final by = rank(a) - rank(b);
    return by != 0 ? by : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// What the page has. [at] is when it was seen, if not just now. A count is null where the service does
/// not give it. [cut]: there are more friends than were read.
typedef _People = ({
  List<Person> friends,
  List<Person> fresh,
  int? following,
  int? followers,
  bool nobody,
  bool cut,
  int? at,
});

/// The Friends tab: the people, or the way to them for someone not signed in.
class FriendsTab extends StatelessWidget {
  const FriendsTab({super.key});

  /// Whether something there waits for an answer.
  static bool waits() {
    final people = online?.kept['people'];
    if (people is Map && (people['fresh'] as List).isNotEmpty) return true;
    final part = meets;
    if (part == null) return false;
    final now = DateTime.fromMillisecondsSinceEpoch(live.now());
    return part.all.any((m) => !m.cancelled && m.next(now) != null && m.answerOf(part.me) == 'seen');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: online!,
    builder: (context, _) => online!.signedIn
        ? const PeoplePage()
        : Scaffold(
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView(
                      children: [
                        const PageTitle('Friends'),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            'Find friends and plan a workout together. You need an account, and to be 18 or over. '
                            'What you train stays on this phone.',
                            style: AppType.say.copyWith(color: context.colors.dim),
                          ),
                        ),
                      ],
                    ),
                  ),
                  pageFoot(
                    BigButton(
                      'Sign in',
                      () => ensureSignedIn(
                        context,
                        'Sign in to find friends, plan a workout together and show your plans. '
                        'What you train stays on this phone. Training together is for 18 and over.',
                        title: 'Train with others',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
  );
}

class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.now = DateTime.now});
  final DateTime Function() now;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  var _asked = 0;
  var _busy = false;

  Future<_People> _ask(SignIn by) async {
    // Asked together. The friends are the page; the numbers and who is new may be missing, as with an
    // older service that has no numbers.
    Future<T?> spare<T>(Future<T> Function(Api api) read) async {
      try {
        return await online!.ask(read);
      } on Problem {
        return null;
      }
    }

    final counting = spare((api) => api.counts());
    final asking = spare((api) => api.followers());
    final friends = <Person>[];
    String? next;
    for (var page = 0; page < _friendPages; page++) {
      final found = await online!.ask((api) => api.friends(cursor: next));
      friends.addAll(found.items);
      next = found.next;
      if (next == null) break;
    }
    final counts = await counting;
    final followers = await asking;
    final nobody =
        followers != null &&
        followers.items.isEmpty &&
        (counts != null
            ? counts.following == 0 && counts.followers == 0
            : (await spare((api) => api.following()))?.items.isEmpty ?? false);

    // A follower who is not a friend is one I do not follow back.
    // Where not all friends were read, nobody can be told apart from them.
    final cut = next != null;
    final mine = {for (final f in friends) f.id};
    final since = {...(online!.kept['newFollowers'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{}};
    final now = widget.now();
    final fresh = <Person>[];
    for (final one in cut || followers == null ? const <Person>[] : followers.items) {
      if (mine.contains(one.id)) continue;
      final first = since[one.id] as int? ?? now.millisecondsSinceEpoch;
      since[one.id] = first;
      if (now.millisecondsSinceEpoch - first < _newFor.inMilliseconds && fresh.length < _newAtMost) fresh.add(one);
    }
    if (followers != null) {
      since.removeWhere((id, _) => !followers.items.any((one) => one.id == id));
      await online!.keep(by, 'newFollowers', since);
    }
    final people = (
      friends: friends,
      fresh: fresh,
      following: counts?.following,
      followers: counts?.followers,
      nobody: nobody,
      cut: cut,
      at: null,
    );
    await online!.keep(by, 'people', {
      'at': now.millisecondsSinceEpoch,
      'friends': [for (final p in friends) p.json],
      'fresh': [for (final p in fresh) p.json],
      'following': counts?.following,
      'followers': counts?.followers,
      'nobody': nobody,
      'cut': cut,
    });
    return people;
  }

  _People? _kept() {
    final json = online!.kept['people'];
    if (json is! Map) return null;
    final kept = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
    List<Person> people(String key) => [for (final p in kept[key] as List) Person.fromJson(p as Map<String, dynamic>)];
    return (
      friends: people('friends'),
      fresh: people('fresh'),
      following: kept['following'] as int?,
      followers: kept['followers'] as int?,
      nobody: kept['nobody'] as bool,
      cut: kept['cut'] == true,
      at: kept['at'] as int,
    );
  }

  /// With what waits to be sent already counted: someone I follow now no longer asks for it.
  Future<(_People, List<String>)> _load() async {
    final by = online!.current;
    if (by == null) throw Problem('signed_out');
    _People people;
    try {
      people = await _ask(by);
    } on Problem catch (p) {
      final kept = p.code == 'offline' && identical(by, online!.current) ? _kept() : null;
      if (kept == null) rethrow;
      people = kept;
    }
    final waiting = [...(await online!.waiting()).where((c) => c.failed == null)];
    // In the order chosen: whom I now follow asks for nothing, and whom I now block, remove or unfollow
    // is no friend any more.
    final following = <String>{}, gone = <String>{};
    for (final c in waiting) {
      final [..., kind, id] = c.path.split('/');
      switch ((c.method, kind)) {
        case ('PUT', 'follows'):
          following.add(id);
          gone.remove(id);
        case ('DELETE', 'follows'):
          following.remove(id);
          gone.add(id);
        case ('PUT', 'blocks') || ('DELETE', 'followers'):
          gone.add(id);
      }
    }
    return (
      (
        friends: [...people.friends.where((p) => !gone.contains(p.id))],
        fresh: [...people.fresh.where((p) => !following.contains(p.id) && !gone.contains(p.id))],
        following: people.following,
        followers: people.followers,
        nobody: people.nobody,
        cut: people.cut,
        at: people.at,
      ),
      [for (final c in waiting) c.label],
    );
  }

  // Coming back, the page asks again by itself.
  void _open(Widget page) => unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page)));

  Future<void> _follow(Person person) async {
    if (_busy) return;
    _busy = true;
    try {
      await send(context, 'Accept ${_name(person)}', 'PUT', '/v1/follows/${person.id}');
      if (mounted) setState(() => _asked++);
    } finally {
      _busy = false;
    }
  }

  String _since(int at) {
    final when = DateTime.fromMillisecondsSinceEpoch(at);
    final now = widget.now();
    String two(int n) => '$n'.padLeft(2, '0');
    final today = when.year == now.year && when.month == now.month && when.day == now.day;
    return today ? 'This is from ${two(when.hour)}:${two(when.minute)}.' : sinceWords(at, now);
  }

  /// One's trainer as a person, with what they changed last; under them the clients.
  Widget _trainer() => ListenableBuilder(
    listenable: coaching!,
    builder: (context, _) {
      final mine = coaching!.mine;
      final change = coaching!.changes.where((c) => !c.seen && !c.asked).lastOrNull?.days.lastOrNull;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (mine != null)
            PersonRow(
              Person(id: mine.trainerId, handle: null, name: '${mine.name.split(' ').first}, your trainer'),
              under: change == null
                  ? 'Your trainer sees your plan and workouts'
                  : 'Changed ${weekdayNames[change.day]}: ${change.new_ ?? 'Rest'}',
              onTap: () => _open(const MyTrainerPage()),
            ),
          CoachRows(trainer: mine == null),
        ],
      );
    },
  );

  /// With a name there is a profile; without one nobody can be added yet. It asks only the name: the face
  /// and who may see one's training are offered on the profile, and until then nothing of it is shown.
  Future<void> _makeProfile(Profile me) async {
    await Navigator.push(context, MaterialPageRoute<bool>(builder: (_) => EditProfilePage(me)));
    await refreshAccount(online!, widget.now());
    if (mounted) setState(() => _asked++);
  }

  @override
  Widget build(BuildContext context) {
    // Over another page it has the way back; as a tab it has none.
    final head = ModalRoute.canPopOf(context) ?? false ? const PageHead() : const SizedBox(height: 12);
    return ListenableBuilder(
      listenable: online!,
      builder: (context, _) {
        final me = keptProfile(online!);
        if (online!.adult && me != null && me.name.isEmpty) return _NoProfile(head, () => _makeProfile(me));
        return Scaffold(
          body: SafeArea(
            child: Loader(
              // The page keeps its name while it loads, and when it did not.
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [head, const PageTitle('Friends')],
              ),
              // Another account has other people.
              of: (online!.accountId, _asked),
              load: _load,
              builder: (context, data) {
                final ((:friends, :fresh, :following, :followers, :nobody, :cut, :at), waiting) = data;
                final why = online!.whyWaiting(DateTime.now());
                final dim = TextStyle(color: context.colors.dim);
                final empty = nobody && fresh.isEmpty && friends.isEmpty;
                // Those whose day is to be seen first, training first; the rest below.
                final ordered = inOrder(friends, widget.now());
                // Who rests today needs no line saying so.
                final today = [...ordered.where((p) => trainsToday(p, widget.now()))];
                final others = [...ordered.where((p) => !trainsToday(p, widget.now()))];
                // Planning needs a friend, and both of age.
                // With no friends yet, my own code stands on the page, where I can have one.
                final code = online!.adult ? me?.handle : null;
                final canPlan = team != null && meets != null && online!.adult && friends.isNotEmpty;
                // With friends, "Add" at the top is enough. With none the page is that one invitation.
                final buttons = canPlan
                    ? pageFoot(BigButton('Plan a workout together', () => openMake(context)))
                    : empty
                    ? pageFoot(
                        code == null
                            ? BigButton('Add a friend', () => _open(const AddPage()))
                            : BigButton('Send my link', () => attempt(context, () => shareText(profileLink(code)))),
                      )
                    : const SizedBox.shrink();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    head,
                    Expanded(
                      child: FootScroll(
                        foot: buttons,
                        children: [
                          PageTitle(
                            'Friends',
                            action: QuietAction(
                              'Add',
                              () => _open(const AddPage()),
                              says: 'Add someone',
                              glyph: Glyphs.addPerson,
                            ),
                          ),
                          if (at != null)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                              child: Text('You are not connected to the internet. ${_since(at)}'),
                            ),
                          if (waiting.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                              child: Text(
                                waiting.length == 1
                                    ? '“${waiting.single}” is waiting. $why'
                                    : '${waiting.length} changes are waiting. ${why.replaceAll('It will', 'They will')}',
                                style: dim,
                              ),
                            ),
                          MeetRows(
                            waiting: [
                              for (final one in fresh)
                                (first) => Waits(
                                  first: first,
                                  face: pictureOf(one.avatar, one.id, 48),
                                  title: '${_name(one)} wants to be friends',
                                  under: 'Accept to plan workouts together.',
                                  onTap: _onPerson(one),
                                  yes: ('Accept', () => _follow(one), 'Accept ${_name(one)}'),
                                ),
                            ],
                            between: [
                              if (today.isNotEmpty) ...[
                                const SectionTitle('Today'),
                                for (final (i, one) in today.indexed)
                                  PersonRow(
                                    one,
                                    under: todayOf(one.week, widget.now()),
                                    line: i > 0,
                                    onTap: _onPerson(one),
                                  ),
                              ],
                              if (others.isNotEmpty) ...[
                                if (today.isNotEmpty) const SectionTitle('Your friends'),
                                for (final (i, one) in others.indexed)
                                  PersonRow(one, line: i > 0, onTap: _onPerson(one)),
                              ],
                            ],
                          ),
                          if (coaching != null) _trainer(),
                          if (empty) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 8,
                                children: online!.adult
                                    ? [
                                        Headline('Train with a friend.', AppType.sheet, header: true),
                                        if (code == null)
                                          Text('Show a friend your code, or type their username.', style: AppType.say)
                                        else
                                          Padding(padding: const EdgeInsets.only(top: 8), child: MyCode(code)),
                                      ]
                                    : [
                                        Text(
                                          'Follow people to use their plans. Training together is for 18 and over.',
                                          style: AppType.say,
                                        ),
                                      ],
                              ),
                            ),
                          ] else ...[
                            if (showingWeek(friends, widget.now()).length >= 2)
                              ValueRow(
                                'Friends this week',
                                under: 'Everyone’s days, side by side',
                                forward: true,
                                onTap: () => _open(FriendsWeekPage(friends, now: widget.now)),
                              ),
                            if (cut)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                                child: Text(
                                  'Not all your friends are listed. Everyone you added is under “You added”.',
                                  style: AppType.small.merge(dim),
                                ),
                              ),
                            // One quiet row: who I added and who added me.
                            Padding(
                              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                              child: Wrap(
                                spacing: 32,
                                children: [
                                  QuietAction(
                                    [
                                      online!.adult ? 'You added' : 'Following',
                                      if (following != null) '$following',
                                    ].join(' '),
                                    () => _open(const PeopleList(PeopleKind.following)),
                                  ),
                                  QuietAction(
                                    [
                                      'Added you',
                                      if (followers != null) followers > 1000 ? '1000+' : '$followers',
                                    ].join(' '),
                                    () => _open(const PeopleList(PeopleKind.followers)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (coaching != null && online!.adult) const CoachStart(),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  VoidCallback? _onPerson(Person person) {
    final handle = person.handle;
    return handle == null ? null : () => _open(PersonPage(handle));
  }
}

String _name(Person person) => person.name.isEmpty ? 'Someone' : person.name;

/// The first time here, before there is a profile to show anyone.
class _NoProfile extends StatelessWidget {
  const _NoProfile(this.head, this.onMake);
  final Widget head;
  final VoidCallback onMake;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final make = pageFoot(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          BigButton('Make my profile', onMake),
          Text(
            'It takes your name, nothing else. Your training stays hidden unless you show it.',
            textAlign: TextAlign.center,
            style: AppType.small.copyWith(color: dim),
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            head,
            Expanded(
              child: FootScroll(
                foot: make,
                children: [
                  const PageTitle('Friends'),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 12,
                      children: [
                        Headline('Train with a friend.', AppType.day, header: true),
                        Text(
                          'Choose a day and a time together. At the gym, see where the others are.',
                          style: AppType.say.copyWith(color: dim),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A person: picture, name, a line about them, and at the right an action or the way on.
class PersonRow extends StatelessWidget {
  const PersonRow(
    this.person, {
    super.key,
    this.under,
    this.onTap,
    this.action,
    this.leading,
    this.says,
    this.line = true,
  });
  static const face = 44.0;
  final Person person;

  /// In the place of the face.
  final Widget? leading;

  /// More for a screen reader.
  final String? says;

  /// The hairline over it.
  final bool line;
  final String? under;
  final VoidCallback? onTap;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(_name(person), style: AppType.list),
        if (says != null) Semantics(label: says, child: const SizedBox.shrink()),
        if (under != null) Text(under!, style: AppType.small.copyWith(color: dim)),
      ],
    );
    final about = Row(
      spacing: 16,
      children: [
        if (!isBigText(context)) leading ?? ExcludeSemantics(child: pictureOf(person.avatar, person.id, face)),
        Expanded(child: words),
        if (action == null && onTap != null) Glyph(Glyphs.forward, size: 16, color: dim),
      ],
    );
    final row = Container(
      constraints: const BoxConstraints(minHeight: 64),
      margin: const EdgeInsets.symmetric(horizontal: 24),
      decoration: BoxDecoration(
        border: line ? Border(top: BorderSide(color: context.colors.line)) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: action == null
            ? about
            // With large words the action goes below.
            : isBigText(context)
            ? Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [about, action!],
              )
            : Row(
                spacing: 12,
                children: [
                  Expanded(child: about),
                  action!,
                ],
              ),
      ),
    );
    if (onTap == null) return MergeSemantics(child: row);
    return MergeSemantics(
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

enum PeopleKind { following, followers, blocked }

/// One of the lists, 20 at a time.
class PeopleList extends StatefulWidget {
  const PeopleList(this.kind, {super.key});
  final PeopleKind kind;

  @override
  State<PeopleList> createState() => _PeopleListState();
}

class _PeopleListState extends State<PeopleList> {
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
      _clear();
    });
  }

  void _clear() {
    _people.clear();
    _next = _failed = null;
    _complete = _loading = false;
  }

  Future<void> _more() async {
    if (_loading || _complete) return;
    _loading = true;
    _failed = null;
    final asked = _of;
    try {
      final page = await online!.ask(
        (api) => switch (widget.kind) {
          PeopleKind.following => api.following(cursor: _next),
          PeopleKind.followers => api.followers(cursor: _next),
          PeopleKind.blocked => api.blocks(cursor: _next),
        },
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

  Future<void> _open(Person person) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => PersonPage(person.handle!)));
    // Whom one follows may have changed there.
    if (mounted) setState(_clear);
  }

  Future<void> _remove(Person person) async {
    if (await removeFollower(context, id: person.id, name: _name(person)) && mounted) {
      setState(() => _people.remove(person));
    }
  }

  Future<void> _undo(Person person, String label, String path) async {
    if (await send(context, '$label ${_name(person)}', 'DELETE', path) && mounted) {
      setState(() => _people.remove(person));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PageHead(),
          Expanded(
            child: ListView.builder(
              itemCount: _people.length + 2,
              // Not the list's own context: a row that asks it for colours misses a change of theme.
              itemBuilder: (_, i) {
                if (i == 0) {
                  return PageTitle(switch (widget.kind) {
                    PeopleKind.following => online!.adult ? 'You added' : 'Following',
                    PeopleKind.followers => 'Added you',
                    PeopleKind.blocked => 'Blocked',
                  });
                }
                if (i <= _people.length) return _row(_people[i - 1]);
                if (_failed case final reason?) return ErrorNote(reason, () => setState(() => unawaited(_more())));
                if (!_complete) {
                  if (!_loading) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _more() : null);
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Loading…', style: TextStyle(color: context.colors.dim)),
                  );
                }
                if (_people.isNotEmpty) return const SizedBox(height: 24);
                final said = Nobody(switch (widget.kind) {
                  PeopleKind.following =>
                    online!.adult ? 'You have not added anyone yet.' : 'You do not follow anyone yet.',
                  PeopleKind.followers => 'Nobody has added you yet.',
                  PeopleKind.blocked => 'You have not blocked anyone.',
                });
                if (widget.kind == PeopleKind.blocked) return said;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    said,
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: BigButton(
                        'Add a friend',
                        () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AddPage())),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _row(Person person) {
    Widget button(String label, String path) =>
        TextAction(label, () => _undo(person, label, path), semanticLabel: '$label ${_name(person)}');
    if (widget.kind == PeopleKind.blocked) {
      return PersonRow(person, action: button('Unblock', '/v1/blocks/${person.id}'));
    }
    // Without a handle there is no page to open, so what the page offers stands here.
    if (person.handle == null) {
      return PersonRow(
        person,
        action: widget.kind == PeopleKind.following
            ? button(online!.adult ? 'Take back' : 'Unfollow', '/v1/follows/${person.id}')
            : TextAction('Remove', () => _remove(person), semanticLabel: 'Remove ${_name(person)}'),
      );
    }
    return PersonRow(person, under: '@${person.handle}', onTap: () => _open(person));
  }
}
