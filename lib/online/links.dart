/// Opening what a link to the app names.
library;

import 'package:fit_app/team/session.dart';
import 'package:fit_app/coach/accept_page.dart';
import 'package:fit_app/coach/coach.dart';
import 'package:fit_app/coach/my_trainer_page.dart';
import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/meet/meet_page.dart';
import 'package:fit_app/online/people_page.dart';
import 'package:fit_app/online/online.dart';

import 'package:fit_app/online/person_page.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/online/site.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/entry.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the plan whose link opened the app, if one did.
Future<void> openSharedPlan(BuildContext context) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  void cannot() => showNote(messenger, 'This link cannot be opened.');
  await attempt(context, () async {
    final id = await takeLink();
    if (id == null) return;
    // A tapped message names a page of one's own (PushPart); signed out it opens nothing.
    if (id.startsWith('open/')) {
      if (online?.signedIn != true) return;
      if (id == 'open/trainer') {
        await coaching?.sync(pull: true);
        if (coaching != null && navigator.mounted) {
          await navigator.push(MaterialPageRoute<void>(builder: (_) => const MyTrainerPage()));
        }
        return;
      }
      await meets?.sync(force: true);
      if (meets == null || !navigator.mounted) return;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => id == 'open/people' ? const PeoplePage() : MeetPage(id.substring('open/meet/'.length)),
        ),
      );
      return;
    }
    // "coach/CODE" is a trainer's invitation.
    if (RegExp(r'^coach/[0-9A-Za-z]{10}$').hasMatch(id)) {
      if (coaching != null && navigator.mounted) await openAccept(navigator.context, code: id.substring(6));
      return;
    }
    // "join/CODE" asks into a team workout.
    if (RegExp(r'^join/[0-9A-Za-z]{8}$').firstMatch(id) != null) {
      if (team != null && navigator.mounted) await openJoin(navigator.context, code: id.substring(5));
      return;
    }
    // "w/CODE" asks into a planned workout.
    if (RegExp(r'^w/[0-9A-Za-z]{9}$').hasMatch(id)) {
      if (navigator.mounted) await openMeetCode(navigator.context, id.substring(2).toUpperCase());
      return;
    }
    // "u/HANDLE" is a profile. Typed by hand it may have capitals, and more after a "?".
    if (id.startsWith('u/')) {
      // After "#" a code its owner showed may follow. It goes to the page alone, for its one use.
      final [link, ...after] = id.substring(2).split('#');
      final code = after.length == 1 && friendCodeShape.hasMatch(after.single) ? after.single : null;
      final handle = link.split('?').first.toLowerCase();
      if (handle.isEmpty) return;
      if (!RegExp(r'^[a-z][a-z0-9_]{2,29}$').hasMatch(handle)) return cannot();
      await navigator.push(MaterialPageRoute<void>(builder: (_) => PersonPage(handle, code: code)));
      return;
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return cannot();
    final found = await online!.ask((api) => api.plan(id));
    final plan = await store.readPlan(json: found.file);
    if (!navigator.mounted) return;
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => PlanPage(plan, published: found.summary, keepBelow: navigator.canPop()),
      ),
    );
  });
}
