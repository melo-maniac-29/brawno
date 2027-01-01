/// Following, reporting and blocking, and how a change that has to wait is said.
library;

import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/sign_in.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

const _whatIsWrong = 'What is wrong? (optional)';

String sentLater() => 'Saved. ${online!.whyWaiting(DateTime.now())}';

/// Makes a change and says how it went: [done] when sent, or that it waits. False when refused.
Future<bool> send(
  BuildContext context,
  String label,
  String method,
  String path, {
  Object? body,
  String? done,
  String? account,
}) {
  final messenger = ScaffoldMessenger.of(context);
  return attempt(context, () async {
    final sent = await online!.change(label, method, path, body: body, account: account);
    if (sent == Sent.later) {
      showNote(messenger, sentLater());
    } else if (done != null) {
      showNote(messenger, done);
    }
  });
}

/// Reports a plan or a profile.
Future<void> report(BuildContext context, {required bool plan, required String id, required String name}) async {
  if (!await ensureSignedIn(context, 'Sign in to report.') || !context.mounted) return;
  final note = TextEditingController();
  final reason = await openSheet<String>(
    context,
    (context) => SingleChildScrollView(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SheetTitle('Report $name', about: 'A person looks at every report.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            // Its name stands over it, where large words have room for a second line.
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [
                ExcludeSemantics(child: Text(_whatIsWrong, style: AppType.text)),
                Semantics(
                  label: _whatIsWrong,
                  child: TextField(controller: note, maxLength: 500, minLines: 1, maxLines: 4),
                ),
              ],
            ),
          ),
          for (final (value, label) in const [
            ('danger', 'It could hurt someone'),
            ('abuse', 'It is abusive'),
            ('spam', 'It is spam'),
            ('other', 'Something else'),
          ])
            SheetOption(null, label, () => Navigator.pop(context, value)),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
  // The sheet is still sliding away with the field in it.
  Future<void>.delayed(const Duration(seconds: 1), note.dispose);
  if (reason == null || !context.mounted) return;
  await send(
    context,
    'Report $name',
    'POST',
    '/v1/reports',
    body: {'about': plan ? 'plan' : 'profile', 'id': id, 'reason': reason, 'note': note.text},
    done: 'Thank you. We will look at it.',
  );
}

/// Removes a follower; true when done or waiting to be sent. An older service would answer "not found",
/// which for a removal counts as done, so it is asked first whether it can.
Future<bool> removeFollower(BuildContext context, {required String id, required String name}) async {
  try {
    await online!.ask((api) => api.counts());
  } on Problem catch (p) {
    if (p.code == 'not_found') {
      if (context.mounted) {
        showNote(ScaffoldMessenger.of(context), 'This is not possible right now. Please try again later.');
      }
      return false;
    }
    // Without internet it waits, like any change.
  }
  if (!context.mounted) return false;
  return send(context, 'Say no to $name', 'DELETE', '/v1/followers/$id');
}

/// Blocks an account. True when done or waiting to be sent.
Future<bool> block(BuildContext context, {required String id, required String name}) async {
  if (!await ensureSignedIn(context, 'Sign in to block someone.') || !context.mounted) return false;
  final sure = await confirm(
    context,
    title: 'Block $name?',
    body:
        'In the app you will not see each other’s plans or profile, and you are no longer friends. '
        'Signed out or on the website, anyone can still see a public profile.',
    action: 'Block',
    cancel: 'Do not block',
  );
  if (!sure || !context.mounted) return false;
  return send(context, 'Block $name', 'PUT', '/v1/blocks/$id', done: '$name is blocked.');
}

/// The page's "more": report and block. [onBlocked] leaves the page.
Widget moreButton(
  BuildContext context, {
  required bool plan,
  required String reportId,
  required String accountId,
  required String reportName,
  required String person,
  required VoidCallback onBlocked,
}) => IconButton(
  tooltip: 'More',
  icon: const Glyph(Glyphs.more),
  onPressed: () async {
    final chosen = await chooseOption<bool>(
      context,
      title: 'More',
      options: [(true, Glyphs.flag, 'Report', null), (false, Glyphs.block, 'Block $person', null)],
    );
    if (chosen == null || !context.mounted) return;
    if (chosen) return report(context, plan: plan, id: reportId, name: reportName);
    if (await block(context, id: accountId, name: person) && context.mounted) onBlocked();
  },
);
