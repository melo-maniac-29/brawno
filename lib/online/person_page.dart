/// Someone else's profile: what they say of themselves, their links and their plans.
library;

import 'package:fit_app/online/actions.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/published.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/plans/paged_plans.dart';
import 'package:fit_app/plans/plan_row.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Someone's listed plans, as a list of plans.
class PersonPlans implements Plans {
  PersonPlans(this.handle);
  final String handle;
  late final _cards = Cards(online!);

  @override
  Future<PlanResults> find(PlanFilter filter, {String? after, int limit = 20}) async {
    final page = await online!.ask((api) => api.profilePlans(handle, cursor: after));
    return (plans: await _cards.of(page.items), next: page.next);
  }
}

typedef _Person = ({Profile profile, bool follows});

class PersonPage extends StatefulWidget {
  const PersonPage(this.handle, {super.key});
  final String handle;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  late final _plans = PersonPlans(widget.handle);
  var _busy = false;

  /// Also counts a follow or unfollow that still waits to be sent.
  Future<_Person> _load() async {
    final profile = await online!.ask((api) => api.profile(widget.handle));
    var follows = profile.follows;
    for (final change in await online!.waiting()) {
      if (change.failed == null && change.path == '/v1/follows/${profile.id}') follows = change.method == 'PUT';
    }
    return (profile: profile, follows: follows);
  }

  var _asked = 0;

  Future<void> _follow(Profile profile, bool follows) async {
    if (_busy) return;
    _busy = true;
    try {
      if (!await ensureSignedIn(context, 'Sign in to follow ${profile.name}.') || !mounted) return;
      await send(
        context,
        '${follows ? 'Unfollow' : 'Follow'} ${profile.name}',
        follows ? 'DELETE' : 'PUT',
        '/v1/follows/${profile.id}',
      );
      if (mounted) setState(() => _asked++);
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    const back = PageTop(back: true);
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: back,
          of: _asked,
          load: _load,
          builder: (context, data) {
            final (:profile, :follows) = data;
            final mine = profile.id == online!.accountId;
            return Column(
              children: [
                PageTop(
                  back: true,
                  action: mine
                      ? null
                      : moreButton(
                          context,
                          plan: false,
                          reportId: profile.id,
                          reportName: profile.name,
                          accountId: profile.id,
                          person: profile.name,
                          onBlocked: () => Navigator.of(context).popUntil((route) => route.isFirst),
                        ),
                ),
                Expanded(
                  child: PagedPlans(
                    source: _plans,
                    filter: planFilter(),
                    heading: 'Plans by ${profile.name}',
                    empty: 'No plans here yet.',
                    leading: [
                      ProfileHead(profile),
                      if (!mine)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                          child: follows
                              ? SlantButton('Following', () => _follow(profile, follows), wide: true)
                              : MainButton('Follow', () => _follow(profile, follows)),
                        ),
                      ProfileLinks(profile.links),
                    ],
                    row: (plan) => PlanRow(plan, byline: false),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The first letters of a name in a square, where a picture would be.
class Initials extends StatelessWidget {
  const Initials(this.name, {super.key, this.size = 72});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final letters = name.split(' ').where((w) => w.isNotEmpty).take(2);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: context.colors.up2, borderRadius: BorderRadius.circular(3)),
        child: Text(
          letters.map((w) => w.characters.first.toUpperCase()).join(),
          textScaler: TextScaler.noScaling,
          style: size < 72 ? text.titleSmall : text.headlineMedium,
        ),
      ),
    );
  }
}

/// The initials, name, line and town.
class ProfileHead extends StatelessWidget {
  const ProfileHead(this.profile, {super.key});
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(header: true, child: Text(profile.name, style: text.headlineLarge!.copyWith(fontSize: 28))),
        if (profile.handle case final handle?) Text('@$handle', style: TextStyle(color: c.dim)),
        for (final line in [profile.line, profile.town])
          if (line.isNotEmpty) Text(line, style: TextStyle(color: c.dim)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
      child: Row(
        spacing: 16,
        children: [
          // Large text needs the whole width.
          if (!isBigText(context))
            if (profile.avatar.isEmpty) Initials(profile.name, size: 88) else FacePicture(profile.avatar, size: 88),
          Expanded(child: words),
        ],
      ),
    );
  }
}

/// Links, each shown by its real address: a name of its own could pass for another site.
class ProfileLinks extends StatelessWidget {
  const ProfileLinks(this.links, {super.key});
  final List<String> links;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final url in links)
          TextAction(url.replaceFirst('https://', ''), () => attempt(context, () => openLink(url)), icon: Icons.link),
      ],
    ),
  );
}
