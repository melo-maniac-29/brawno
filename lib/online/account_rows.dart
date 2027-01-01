/// The rows of You that are about the account: me and my profile and what did not work, under the
/// title; the people I follow, with the other rows. Without an account, the one row that leads to it.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class TrainWithOthers extends StatelessWidget {
  const TrainWithOthers({super.key});

  @override
  Widget build(BuildContext context) {
    // Not signed in and let in all the same: a session that ended.
    final ended = !online!.locked;
    final title = ended ? 'Sign in again' : 'Train with others';
    return ValueRow(
      title,
      under: ended
          ? 'For your profile and friends. Training goes on without it'
          : 'Find friends and plan a workout. Needs an account, 18 and over',
      forward: true,
      onTap: () => ensureSignedIn(
        context,
        'Sign in to find friends, plan a workout together and show your plans. What you train stays on this phone. '
        'Training together is for 18 and over.',
        title: title,
      ),
    );
  }
}

class AccountRows extends StatelessWidget {
  const AccountRows({super.key, this.now = DateTime.now, this.action});
  final DateTime Function() now;

  /// At the right of the row that says who.
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    return ListenableBuilder(
      listenable: online!,
      builder: (context, _) {
        final me = keptProfile(online!);
        final name = me == null || me.name.isEmpty ? null : me.name;
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
              child: SizedBox(
                width: double.infinity,
                // With large words what is to do goes below.
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 16,
                  children: [
                    _Me(
                      name: name,
                      avatar: me?.avatar ?? '',
                      id: me?.id ?? online!.accountId ?? '',
                      onTap: () => open(ProfilePage(now: now)),
                    ),
                    ?action,
                  ],
                ),
              ),
            ),
            FutureBuilder(
              future: online!.waiting(),
              builder: (context, waiting) => waiting.data?.any((c) => c.failed != null) ?? false
                  ? ValueRow('A change could not be sent', forward: true, onTap: () => open(const AccountPage()))
                  : const SizedBox.shrink(),
            ),
            if (mustAgree(online!))
              ValueRow(
                'Your training here is not on your profile',
                forward: true,
                onTap: () => open(SeePage(now: now)),
              ),
            if (shownDropped(online!) != null)
              ValueRow(
                'A choice of what people see was not saved',
                forward: true,
                onTap: () => open(SeePage(now: now)),
              ),
          ],
        );
      },
    );
  }
}

class PeopleRow extends StatelessWidget {
  const PeopleRow({super.key});

  @override
  Widget build(BuildContext context) => ValueRow(
    'Friends',
    forward: true,
    onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PeoplePage())),
  );
}

class _Me extends StatelessWidget {
  const _Me({required this.name, required this.avatar, required this.id, required this.onTap});
  final String? name;
  final String avatar, id;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 12,
            children: [
              pictureOf(avatar, id, 44),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (name != null) Text(name!, style: AppType.list),
                    Text('Your profile', style: AppType.small.copyWith(color: context.colors.dim)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
