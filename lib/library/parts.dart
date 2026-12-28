/// Pieces shared by the Library and routine screens.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' show Exercise;
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// True when the text is so large that side by side no longer works.
bool largeText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 15;

Future<Map<String, Exercise>> exercisesById(Iterable<String> ids) async {
  final found = await Future.wait([for (final id in ids.toSet()) store.exercise(id: id)]);
  return {for (final e in found) e.id: e};
}

/// Loads from the core and loads again when the data or settings change, when
/// the page comes back into view, or when [of] changes. The old content stays
/// while loading; a failure is shown in plain words.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder, this.header, this.of});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  /// Shown above the loading and failure states.
  final Widget? header;

  /// What is being loaded, when that can change.
  final Object? of;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  (T,)? _data;
  String? _error;
  var _latest = 0;
  bool? _visible;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_load);
    settings.addListener(_load);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled && (ModalRoute.isCurrentOf(context) ?? true);
    if (_visible == null || visible && !_visible!) _load();
    _visible = visible;
  }

  @override
  void didUpdateWidget(Loader<T> old) {
    super.didUpdateWidget(old);
    if (old.of != widget.of) _load();
  }

  @override
  void dispose() {
    dataChanged.removeListener(_load);
    settings.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final mine = ++_latest;
    (T,)? data;
    String? error;
    try {
      data = (await widget.load(),);
    } on Object catch (e) {
      error = errorText(e);
    }
    // A later load has the newer answer.
    if (!mounted || mine != _latest) return;
    setState(() {
      _data = data ?? _data;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error == null && _data != null) return widget.builder(context, _data!.$1);
    return ListView(
      children: [
        ?widget.header,
        if (_error != null) ...[
          Padding(padding: const EdgeInsets.all(20), child: Text(_error!)),
          Center(child: TextAction('Try again', _load)),
        ],
      ],
    );
  }
}

/// Runs a change, saying why if the core refuses it.
Future<bool> attempt(BuildContext context, Future<void> Function() change) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await change();
    return true;
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    return false;
  }
}

/// Asks before something that cannot be undone.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Text(body),
        actions: [
          TextAction(cancel, () => Navigator.pop(context, false)),
          const SizedBox(width: 12),
          TextAction(action, () => Navigator.pop(context, true), danger: true),
        ],
      ),
    ) ??
    false;

/// A bottom sheet with one row per choice.
Future<T?> choose<T>(BuildContext context, String title, List<(String, T)> options, {T? current}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
                child: Text(title, style: Theme.of(context).textTheme.titleMedium),
              ),
              for (final (label, value) in options)
                LineTap(
                  selected: value == current,
                  onTap: () => Navigator.pop(context, value),
                  child: Text(label, style: value == current ? const TextStyle(fontWeight: FontWeight.w700) : null),
                ),
            ],
          ),
        ),
      ),
    );

/// A full-width row under a hairline.
class LineTap extends StatelessWidget {
  const LineTap({super.key, required this.child, this.onTap, this.selected, this.minHeight = 52});
  final Widget child;
  final VoidCallback? onTap;
  final bool? selected;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      decoration: BoxDecoration(
        color: selected == true ? context.colors.up : null,
        border: Border(top: BorderSide(color: context.colors.line)),
      ),
      alignment: Alignment.centerLeft,
      child: child,
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// The line at the top of a pushed page. It wraps when the text is large.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.left, this.right});
  final Widget left;
  final Widget? right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [left, ?right],
      ),
    ),
  );
}

/// The look of the text fields in the design.
InputDecoration fieldDecoration(BuildContext context, {String? hint, String? suffix}) {
  final c = context.colors;
  OutlineInputBorder border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: color),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: TextStyle(color: c.dim),
    suffixText: suffix,
    suffixStyle: TextStyle(color: c.dim),
    filled: true,
    fillColor: c.up,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
    constraints: const BoxConstraints(minHeight: 52),
    enabledBorder: border(c.line),
    focusedBorder: border(c.ink),
  );
}
