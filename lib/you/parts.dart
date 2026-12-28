import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/dates.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show AnyhowException;
import 'package:material_ui/material_ui.dart';

/// An error from the core in plain words.
String errorText(Object error) => error is AnyhowException ? error.message.split('\n').first : '$error';

void showError(BuildContext context, Object error) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(error))));

/// Loads [fetch] at once and again whenever the saved data changed.
mixin Reloads<W extends StatefulWidget, D> on State<W> {
  D? data;
  String? problem;
  var _asked = 0;

  Future<D> fetch();

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(reload);
    reload();
  }

  @override
  void dispose() {
    dataChanged.removeListener(reload);
    super.dispose();
  }

  Future<void> reload() async {
    final asked = ++_asked;
    D? got;
    String? failed;
    try {
      got = await fetch();
    } catch (error) {
      failed = errorText(error);
    }
    // An older answer that arrives late is ignored.
    if (!mounted || asked != _asked) return;
    setState(() {
      data = got ?? data;
      problem = failed;
    });
  }
}

class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, this.onRetry, {super.key});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: TextStyle(color: context.colors.hotText)),
        TextAction('Try again', onRetry),
      ],
    ),
  );
}

/// The top of a page opened over the tabs: an action on each side and a title between.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.left, this.title, this.right});
  final Widget left;
  final String? title;
  final Widget? right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 7, 20, 7),
    child: Row(
      children: [
        left,
        Expanded(
          child: title == null
              ? const SizedBox()
              : Semantics(
                  header: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(title!, style: Theme.of(context).textTheme.titleMedium),
                  ),
                ),
        ),
        right ?? const SizedBox(width: 36),
      ],
    ),
  );
}

/// A page opened over the tabs.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.top, required this.child});
  final TopBar top;
  final Widget child;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          top,
          Expanded(child: child),
        ],
      ),
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
    child: Semantics(
      header: true,
      child: Text(text, style: const TextStyle(fontWeight: FontWeight.w700)),
    ),
  );
}

/// The plain sentence at the top of a page.
class Say extends StatelessWidget {
  const Say(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 6, 20, 18),
    child: Text(text, style: Theme.of(context).textTheme.headlineMedium),
  );
}

/// A full-width line with a thin rule above.
class Ruled extends StatelessWidget {
  const Ruled({super.key, required this.child, this.onTap, this.minHeight = 68});
  final Widget child;
  final VoidCallback? onTap;
  final double minHeight;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      width: double.infinity,
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: context.colors.line)),
      ),
      alignment: Alignment.centerLeft,
      child: child,
    ),
  );
}

/// One finished workout: name, when and how long, and its exercises standing on a line.
class WorkoutBlock extends StatelessWidget {
  const WorkoutBlock(this.summary, {super.key, required this.now, required this.onTap});
  final WorkoutSummary summary;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summary.name, style: Theme.of(context).textTheme.titleMedium),
                  Text(
                    '${relativeDay(dayOf(summary.startedMs), now)}, '
                    '${minutesText(Duration(milliseconds: summary.endedMs - summary.startedMs))}',
                    style: TextStyle(color: context.colors.dim),
                  ),
                ],
              ),
            ),
            ExerciseLine(summary.exerciseIds.take(6).toList(), height: 96),
          ],
        ),
      ),
    ),
  );
}

/// Asks before something that cannot be taken back.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? body,
  required String yes,
  required String no,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: body == null ? null : Text(body),
        actionsOverflowButtonSpacing: 4,
        actions: [
          TextAction(no, () => Navigator.pop(context, false)),
          const SizedBox(width: 16),
          TextAction(yes, () => Navigator.pop(context, true), danger: true),
        ],
      ),
    ) ??
    false;
