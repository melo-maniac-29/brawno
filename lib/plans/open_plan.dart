/// Opening a plan file, chosen here or handed over by another app.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/plans/plan_page.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/files.dart';
import 'package:material_ui/material_ui.dart';

/// Lets a file be picked and shows what is in it.
Future<void> openPlanFile(BuildContext context) => _show(context, openFile);

/// Shows the file another app handed over, if there is one.
Future<void> openReceivedPlan(BuildContext context) => _show(context, takeReceivedFile);

/// Nothing is saved here: the plan's page does that. A bad file says why.
Future<void> _show(BuildContext context, Future<String?> Function() read) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  try {
    final json = await read();
    if (json == null) return;
    final plan = await store.readPlan(json: json);
    if (!navigator.mounted) return;
    // Something is open over the tabs, such as a running workout: it stays there.
    final busy = settings.value.welcomed && navigator.canPop();
    await navigator.push(MaterialPageRoute<void>(builder: (_) => PlanPage(plan, keepBelow: busy)));
  } on Object catch (e) {
    if (context.mounted) messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
  }
}
