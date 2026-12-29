/// "My clients" under You: who has trained, who to look at first, and inviting.
library;

import 'package:fit_app/coach/client_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/invite.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:fit_app/week/week_strip.dart';
import 'package:material_ui/material_ui.dart';

/// From this many on, a name can be searched for.
const _searchFrom = 8;

/// One line about a client, and where they stand in the list: the lower, the sooner to look.
typedef Standing = ({String words, int rank});

/// How a client is doing this week, in neutral words. [now] is today.
Standing standing(CoachClient client, DateTime now) {
  if (client.kept) return (words: 'Ended. You kept what they shared.', rank: 100);
  final last = client.lastTrained;
  final trained = last == null
      ? 'No workouts yet'
      : 'Last trained ${fullDay(DateTime.fromMillisecondsSinceEpoch(last), now)}';
  // Their phone has not said anything of this week, so nothing is known to be missed.
  if (client.weekOf != dateText(weekStart(now))) return (words: trained, rank: 20);
  final missed = [
    for (var day = 0; day < now.weekday - 1; day++)
      if (client.planned & (1 << day) != 0 && client.done & (1 << day) == 0) weekdayNames[day],
  ];
  if (missed.isNotEmpty) {
    final words = missed.length > 2 ? 'Missed ${missed.length} days' : 'Missed ${missed.join(' and ')}';
    return (words: words, rank: 10 - missed.length);
  }
  final planned = _ones(client.planned);
  if (planned == 0) return (words: trained, rank: 30);
  return (words: '${_ones(client.done)} of $planned done', rank: 40);
}

int _ones(int mask) => [for (var i = 0; i < 7; i++) (mask >> i) & 1].fold(0, (a, b) => a + b);

class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key});

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  String _search = '';
  String? _offline;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      await coaching!.refresh();
      if (mounted) setState(() => _offline = null);
    } on Problem catch (p) {
      if (mounted) setState(() => _offline = p.sentence);
    }
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: PageTop(
      back: true,
      title: 'My clients',
      action: SlantButton('Invite', () => openInvite(context), icon: Icons.add),
    ),
    child: ListenableBuilder(listenable: coaching!, builder: (context, _) => _list(context)),
  );

  Widget _list(BuildContext context) {
    final part = coaching!;
    final c = context.colors;
    final dim = TextStyle(color: c.dim);
    final now = today();
    final all = [for (final client in part.clients) (client, standing(client, now))]
      ..sort((a, b) {
        final rank = a.$2.rank.compareTo(b.$2.rank);
        return rank != 0 ? rank : a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase());
      });
    final wanted = _search.trim().toLowerCase();
    final shown = [
      for (final one in all)
        if (one.$1.name.toLowerCase().contains(wanted)) one,
    ];
    Widget words(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
      child: Text(text, style: dim),
    );
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (all.length >= _searchFrom)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Search by name', prefixIcon: Icon(Icons.search)),
              onChanged: (text) => setState(() => _search = text),
            ),
          ),
        if (all.isEmpty) const Say('Nobody has accepted yet.'),
        for (final (client, standing) in shown) _Client(client, standing.words, now),
        if (part.invited.isNotEmpty) ...[
          const SectionTitle('Invitations not used yet'),
          for (final open in part.invited)
            Ruled(
              child: Row(
                spacing: 16,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(open.code, semanticsLabel: 'Code ${open.code.split('').join(' ')}'),
                        Text('Until ${fullDay(open.expires, now)}', style: dim),
                      ],
                    ),
                  ),
                  TextAction(
                    'Take back',
                    () => attempt(context, () => part.decline(open.code)),
                    semanticLabel: 'Take back the code ${open.code}',
                  ),
                ],
              ),
            ),
        ],
        if (all.isNotEmpty)
          words(
            'Open someone to change their coming days. They see it the next time they open the app. '
            'Finished workouts never change.',
          ),
        if (_offline != null) words(_offline!),
      ],
    );
  }
}

class _Client extends StatelessWidget {
  const _Client(this.client, this.words, this.now);
  final CoachClient client;
  final String words;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final dim = TextStyle(color: c.dim);
    final waiting = client.waiting > 0;
    return Ruled(
      onTap: () =>
          Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ClientPage(client.relation, client.name))),
      child: Column(
        children: [
          Row(
            spacing: 16,
            children: [
              if (!isBigText(context)) Initials(client.name, size: 48),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(client.name, style: Theme.of(context).textTheme.titleSmall),
                    Text(words, style: dim),
                    if (waiting) Text('Your changes are waiting to be sent', style: dim),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: c.dim),
            ],
          ),
          if (!client.kept) _Week(client, now),
        ],
      ),
    );
  }
}

/// This week of a client: ticked when trained, filled when planned.
class _Week extends StatelessWidget {
  const _Week(this.client, this.now);
  final CoachClient client;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = Theme.of(context).textTheme.labelSmall!.copyWith(color: c.dim);
    final current = client.weekOf == dateText(weekStart(now));
    bool on(int mask, int day) => mask & (1 << day) != 0;
    return Semantics(
      label: [
        for (var i = 0; i < 7; i++)
          if (current && on(client.done, i))
            '${weekdayNames[i]} done'
          else if (on(client.planned, i))
            '${weekdayNames[i]} planned',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Column(
                  spacing: 4,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(weekdayNames[i][0], style: style),
                    ),
                    DayBlock(
                      width: 30,
                      height: 22,
                      color: current && on(client.done, i) ? c.hot : (on(client.planned, i) ? c.planned : null),
                      border: current && on(client.done, i) ? c.hot : (on(client.planned, i) ? c.planned : c.up2),
                      child: current && on(client.done, i)
                          ? const Icon(Icons.check, size: 14, color: Colors.white)
                          : null,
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
