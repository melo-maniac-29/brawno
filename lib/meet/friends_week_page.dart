/// Friends this week: the day bars of those who show their week. No numbers beside each other, no order
/// by who did more, nothing to like, and it ends.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/graphs.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:material_ui/material_ui.dart';

/// The most friends shown.
const _atMost = 20;

/// Those of [friends] who show this week, with a workout in it: who trains today first, then by name.
List<Person> showingWeek(List<Person> friends, DateTime now) {
  final monday = dateText(weekStart(now));
  return inOrder([
    for (final p in friends)
      if (p.week case final week? when week['of'] == monday && WeekGraph.has(week)) p,
  ], now);
}

class FriendsWeekPage extends StatelessWidget {
  const FriendsWeekPage(this.friends, {super.key, this.now = DateTime.now});

  /// As People has them: nothing is asked again.
  final List<Person> friends;
  final DateTime Function() now;

  String _today(Data week) {
    final today = (week['days'] as List)[now().weekday - 1] as Map?;
    if (today == null) return 'Rests today';
    return '${today['name']} today${(today['done'] as int) > 0 ? ', done' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    final shown = showingWeek(friends, now()).take(_atMost).toList();
    final dim = TextStyle(color: context.colors.dim);
    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const PageHead(),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  const PageTitle('Friends this week'),
                  if (shown.isEmpty) const Nobody('None of your friends shows their week.'),
                  for (final person in shown) _friend(person, open),
                  if (shown.isNotEmpty)
                    ListenableBuilder(
                      listenable: online!,
                      builder: (context, _) {
                        final mine = cachedShown(online!)?.of(Graph.week);
                        return Padding(
                          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                          child: Text(
                            [
                              'Friends who show their week.',
                              if (mine != null)
                                mine == Audience.nobody ? 'They do not see yours.' : 'They see yours too.',
                            ].join(' '),
                            style: dim,
                          ),
                        );
                      },
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: TextAction('What people see', () => open(SeePage(now: now))),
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

  Widget _friend(Person person, void Function(Widget) open) {
    final handle = person.handle;
    final onTap = handle == null ? null : () => open(PersonPage(handle));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PersonRow(person, under: _today(person.week!), onTap: onTap),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 0, 22, 8),
          child: DayBars(weekBars(person.week!, now()).days, onTap: onTap),
        ),
      ],
    );
  }
}
