/// Opening the plan of a shared link.
library;

import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/platform.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/team/session.dart';
import 'package:fit_app/team/team_page.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:material_ui/material_ui.dart';

/// Shows the plan whose link opened the app, if one did.
Future<void> openSharedPlan(BuildContext context) async {
  final navigator = Navigator.of(context);
  await attempt(context, () async {
    final id = await takeLink();
    if (id == null) return;
    // "join/CODE" asks into a team workout.
    if (RegExp(r'^join/[0-9A-Za-z]{8}$').firstMatch(id) != null) {
      if (team != null) {
        await navigator.push(MaterialPageRoute<void>(builder: (_) => TeamPage(code: id.substring(5))));
      }
      return;
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return;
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
