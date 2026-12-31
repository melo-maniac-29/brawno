/// The rows of You that are about the account: me and my profile and what did not work, under the
/// title; the people I follow, with the other rows. Without an account, the one row that leads to it.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class TrainWithOthers extends StatelessWidget {
  const TrainWithOthers({super.key});

  @override
  Widget build(BuildContext context) => ValueRow(
    'Train with others',
    under: 'Find friends and plan a workout. Needs an account',
    forward: true,
    onTap: () => ensureSignedIn(
      context,
      'Sign in to find friends, plan a workout together and show your plans. What you train stays on this phone.',
      title: 'Train with others',
    ),
  );
}

class AccountRows extends StatelessWidget {
  const AccountRows({super.key, this.now = DateTime.now});
  final DateTime Function() now;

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
            _Me(
              name: name,
              avatar: me?.avatar ?? '',
              onTap: () => open(ProfilePage(now: now)),
            ),
            FutureBuilder(
              future: online!.waiting(),
              builder: (context, waiting) => waiting.data?.any((c) => c.failed != null) ?? false
                  ? ValueRow('A change could not be sent', forward: true, onTap: () => open(const AccountPage()))
                  : const SizedBox.shrink(),
            ),
            if (cachedShown(online!) case final shown? when mustAgree(online!, shown))
              ValueRow(
                'Your training here is not on your profile',
                forward: true,
                onTap: () => open(SeePage(now: now)),
              ),
            if (online!.kept['dropped'] == true)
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

/// Only for someone who follows anyone.
class PeopleRow extends StatelessWidget {
  const PeopleRow({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: online!,
    builder: (context, _) => !keptFollows(online!)
        ? const SizedBox.shrink()
        : ValueRow(
            'People',
            forward: true,
            onTap: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const PeoplePage(blocked: false))),
          ),
  );
}

class _Me extends StatelessWidget {
  const _Me({required this.name, required this.avatar, required this.onTap});
  final String? name;
  final String avatar;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              spacing: 16,
              children: [
                pictureOf(avatar, name ?? '', 56),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (name != null) Text(name!, style: AppType.weight(650, 17)),
                      Text('Your profile', style: AppType.small.copyWith(color: context.colors.dim)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
