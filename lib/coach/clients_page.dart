/// "My clients" under You: who needs a look today, and inviting.
library;

import 'package:fit_app/coach/client_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/invite.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

/// From this many on, a name can be searched for.
const _searchFrom = 8;

/// One line about a client, and where they stand in the list: the lower, the sooner to look.
typedef Standing = ({String words, int rank});

/// "Monday, Wednesday and Friday".
String _listed(List<String> words) =>
    words.length < 2 ? words.join() : '${words.sublist(0, words.length - 1).join(', ')} and ${words.last}';

/// The days of [mask], Monday first.
List<String> _days(int mask) => [
  for (var i = 0; i < 7; i++)
    if (mask & (1 << i) != 0) weekdayNames[i],
];

/// The days of the week the client's plan has, without those from before coaching began that
/// nothing was done on: nobody can know what was meant for them.
int plannedSince(CoachClient client, DateTime now) {
  final monday = weekStart(now);
  final first = dayOf(client.fromMs);
  var planned = client.planned;
  for (final (i, day) in daysFrom(monday, 7).indexed) {
    if (day.isBefore(first) && client.done & (1 << i) == 0) planned &= ~(1 << i);
  }
  return planned;
}

/// How a client is doing, in neutral words. [now] is today, [asks] what they ask to have back, as
/// far as their training has been read here.
Standing standing(CoachClient client, DateTime now, {List<CoachChange> asks = const []}) {
  // Else as the list says, unless an answer waits to be sent.
  final listed = client.waiting == 0 ? client.asks : 0;
  final asked = asks.isNotEmpty
      ? {
          for (final ask in asks)
            for (final day in ask.days) weekdayNames[day.day],
        }.toList()
      : _days(listed);
  if (asks.isNotEmpty || listed != 0) {
    final which = asked.isEmpty || asked.length > 2 ? 'the old plan' : _listed(asked);
    return (words: 'Wants $which back', rank: 0);
  }
  final monday = weekStart(now);
  if (client.weekOf != dateText(monday)) {
    // Their phone has not said anything of this week, so nothing is known of it.
    final of = client.weekOf;
    if (of == null) return (words: 'Nothing from their phone yet', rank: 20);
    final week = DateTime.parse(of);
    // A week ahead is where their clock is.
    if (week.isAfter(monday) || of == dateText(DateTime(monday.year, monday.month, monday.day - 7))) {
      return (words: 'Nothing from this week yet', rank: 20);
    }
    // The end of the last week it told about: it has sent nothing since.
    final sunday = DateTime(week.year, week.month, week.day + 6);
    return (words: 'Did not send anything since ${sunday.day} ${monthName(sunday, now)}', rank: 20);
  }
  final before = (1 << (now.weekday - 1)) - 1;
  final mask = plannedSince(client, now);
  // Not "missed": a workout may be on a phone that has not sent it.
  final open = _days(mask & before & ~client.done);
  if (open.isNotEmpty) {
    final words = open.length > 1 ? '${open.length} workouts not done yet' : 'No workout on ${open.single} yet';
    return (words: words, rank: 10 - open.length);
  }
  final planned = _days(mask).length, done = _days(client.done).length;
  final rank = done == 0 ? 20 : 30;
  if (planned == 0) {
    final last = client.lastTrained;
    final words = last == null
        ? 'No workouts yet'
        : 'Last trained ${fullDay(DateTime.fromMillisecondsSinceEpoch(last), now)}';
    return (words: words, rank: rank);
  }
  return (words: done >= planned ? 'All done this week' : '$done of $planned done', rank: rank);
}

/// Days counted as not done come from what their phone last sent. Said where the last workout it sent
/// is older than the latest of them: it may have nothing newer, or not have sent it.
String? countedFrom(CoachClient client, DateTime now) {
  final monday = weekStart(now);
  if (client.weekOf != dateText(monday)) return null;
  final open = plannedSince(client, now) & ~client.done & ((1 << (now.weekday - 1)) - 1);
  if (open == 0) return null;
  final last = client.lastTrained;
  if (last == null) return 'No workout from their phone yet.';
  final day = dayOf(last);
  if (!day.isBefore(daysFrom(monday, 7)[open.bitLength - 1])) return null;
  return 'Counted from their last workout here, ${relativeDay(day, now, inText: true)}.';
}

typedef _Row = ({CoachClient client, Standing standing});

class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key});

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  String _search = '';
  String? _offline;

  /// The service has nothing of coaching, so nothing that needs it is offered.
  var _none = false;

  /// Counts up each time what is held has changed.
  var _held = 0;

  @override
  void initState() {
    super.initState();
    coaching!.addListener(_changed);
    _refresh();
  }

  @override
  void dispose() {
    coaching?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() => _held++);
  }

  Future<void> _refresh() async {
    try {
      await coaching!.refresh();
      if (mounted) setState(() => _offline = null);
    } on Problem catch (p) {
      if (p.code == 'not_found') return _noCoaching();
      if (mounted) setState(() => _offline = p.sentence);
    }
  }

  void _noCoaching() {
    if (!mounted) return;
    setState(() {
      _none = true;
      _offline = noCoaching;
    });
  }

  Future<void> _invite() async {
    if (!await openInvite(context)) _noCoaching();
  }

  /// The clients with their sentence, the one to look at first.
  Future<List<_Row>> _load() async {
    final part = coaching!;
    final account = part.online.accountId;
    final now = today();
    final rows = <_Row>[];
    for (final client in [...part.clients]) {
      var asks = <CoachChange>[];
      if (account != null) {
        try {
          asks = (await store.bookWaiting(account: account, relation: client.relation, today: dateText(now))).asks;
        } on Object {
          // Gone meanwhile; the next load leaves it out.
        }
      }
      rows.add((client: client, standing: standing(client, now, asks: asks)));
    }
    return rows..sort((a, b) {
      final rank = a.standing.rank.compareTo(b.standing.rank);
      return rank != 0 ? rank : a.client.name.toLowerCase().compareTo(b.client.name.toLowerCase());
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHead(action: _none ? null : QuietAction('Invite', _invite)),
          Expanded(
            child: Loader(of: _held, load: _load, builder: _list),
          ),
        ],
      ),
    ),
    bottomNavigationBar: ListenableBuilder(
      listenable: coaching!,
      builder: (context, _) => _none || coaching!.clients.isNotEmpty
          ? const SizedBox.shrink()
          : pageFoot(BigButton('Invite someone', _invite)),
    ),
  );

  Widget _list(BuildContext context, List<_Row> all) {
    final part = coaching!;
    // Signed out meanwhile: what was read before is nobody's to see.
    if (part.clients.isEmpty) all = const [];
    final dim = AppType.text.copyWith(color: context.colors.dim);
    final now = today();
    final wanted = _search.trim().toLowerCase();
    final shown = [
      for (final row in all)
        if (row.client.name.toLowerCase().contains(wanted)) row,
    ];
    Widget words(String text, {TextStyle? style}) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(text, style: style ?? dim),
    );
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: shown.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageTitle('My clients'),
              if (all.length >= _searchFrom)
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: TextField(
                    decoration: const InputDecoration(
                      hintText: 'Search by name',
                      prefixIcon: Center(widthFactor: 1, child: Glyph(Glyphs.search)),
                    ),
                    onChanged: (text) => setState(() => _search = text),
                  ),
                ),
              // What the marks of a week mean, once.
              if (all.any((r) => r.client.weekOf == dateText(weekStart(now))))
                ExcludeSemantics(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                    // One text, so that large words go on to a second line.
                    child: Text.rich(
                      TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Container(width: 6, height: 6, color: context.colors.ink),
                          ),
                          const TextSpan(text: '  Workout planned     '),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.middle,
                            child: Glyph(Glyphs.check, size: 16, stroke: 2.6, color: context.colors.ink),
                          ),
                          const TextSpan(text: '  Done'),
                        ],
                      ),
                      style: AppType.small.copyWith(color: context.colors.dim),
                    ),
                  ),
                ),
              if (all.isEmpty && !_none) ...[
                const Nobody('No clients yet.'),
                words(
                  'Here you see how each client is doing, and change their plan. They see what you will see before '
                  'they say yes.',
                ),
              ],
            ],
          );
        }
        if (i <= shown.length) return _Client(shown[i - 1], now);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (part.invited.isNotEmpty) ...[
              const SectionTitle('Not used yet'),
              for (final open in part.invited) _Code(open, now),
            ],
            if (_offline != null) words(_offline!),
          ],
        );
      },
    );
  }
}

/// One client, heard and tapped as one thing.
class _Client extends StatelessWidget {
  const _Client(this.row, this.now);
  final _Row row;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final (:client, :standing) = row;
    final dim = AppType.small.copyWith(color: context.colors.dim);
    final waiting = client.waiting > 0;
    final current = client.weekOf == dateText(weekStart(now));
    final mask = current ? plannedSince(client, now) : 0;
    final planned = _days(mask);
    final done = current ? _days(client.done) : const <String>[];
    final bars = <DayBar>[
      for (var i = 0; i < 7; i++)
        if (current && (mask | client.done) & (1 << i) != 0)
          (day: weekdayNames[i], done: client.done & (1 << i) != 0, today: i == now.weekday - 1),
    ];
    // An ask stands first, and counts nothing.
    final counted = standing.rank == 0 ? null : countedFrom(client, now);
    final says = [
      client.name,
      standing.words[0].toLowerCase() + standing.words.substring(1),
      ?counted,
      if (planned.isNotEmpty) 'planned ${_listed(planned)}',
      if (planned.isNotEmpty || done.isNotEmpty) done.isEmpty ? 'none done' : '${_listed(done)} done',
      if (waiting) 'your changes are waiting to be sent',
    ].join(', ');
    void open() =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ClientPage(client.relation, client.name)));
    return Semantics(
      container: true,
      button: true,
      label: says,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                spacing: 16,
                children: [
                  if (!isBigText(context))
                    pictureOf(
                      (coaching!.online.kept['faces'] as Map?)?[client.account] as String? ?? '',
                      client.account,
                      PictureRow.round,
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(client.name, style: AppType.weight(600, 19)),
                        Text(standing.words, style: dim),
                        if (counted != null) Text(counted, style: dim),
                        if (waiting) Text('Your changes are waiting to be sent', style: dim),
                      ],
                    ),
                  ),
                  Glyph(Glyphs.forward, size: 16, color: context.colors.dim),
                ],
              ),
              if (bars.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: DayBars(bars, onTap: null)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A code nobody has used yet.
class _Code extends StatelessWidget {
  const _Code(this.open, this.now);
  final Invited open;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 4, 24, 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      children: [
        MergeSemantics(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(codeGroups(open.code), semanticsLabel: codeSays(open.code), style: AppType.weight(650, 17)),
              Text('Until ${codeDay(open.expires)}', style: AppType.small.copyWith(color: context.colors.dim)),
            ],
          ),
        ),
        QuietAction(
          'Take back',
          () => attempt(context, () => coaching!.decline(open.code)),
          says: 'Take back the code ${open.code}',
        ),
      ],
    ),
  );
}
