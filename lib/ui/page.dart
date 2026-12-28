/// The parts a page is built from.
library;

import 'package:fit_app/app.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the text is so large that side by side no longer works.
bool isBigText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// Loads from the core and loads again when the data or settings change, when
/// the page or app comes back into view, or when [of] changes. The old content
/// stays while loading; a failure is shown in plain words.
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
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(_load);
    settings.addListener(_load);
    // "Today" may be another day by the time the app comes back.
    _lifecycle = AppLifecycleListener(onResume: _load);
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
    _lifecycle.dispose();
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
    return ListView(children: [?widget.header, if (_error != null) ErrorNote(_error!, _load)]);
  }
}

/// What went wrong, and another go.
class ErrorNote extends StatelessWidget {
  const ErrorNote(this.message, this.onRetry, {super.key});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(message, style: TextStyle(color: context.colors.hotText)),
        TextAction('Try again', onRetry),
      ],
    ),
  );
}

/// The top of a page opened over the tabs: an action on each side, and a title
/// between. Without a title the two sides wrap when the text is large.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.left, this.title, this.right});
  final Widget left;
  final String? title;
  final Widget? right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
    child: SizedBox(
      width: double.infinity,
      child: title == null
          ? Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              children: [left, ?right],
            )
          : Row(
              children: [
                left,
                Expanded(
                  child: Semantics(
                    header: true,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(title!, style: Theme.of(context).textTheme.titleMedium),
                    ),
                  ),
                ),
                right ?? const SizedBox(width: 40),
              ],
            ),
    ),
  );
}

/// A page opened over the tabs.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.top, required this.child});
  final Widget top;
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
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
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
    padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
    child: Text(text, style: Theme.of(context).textTheme.headlineMedium),
  );
}

/// A full-width row under a hairline.
class Ruled extends StatelessWidget {
  const Ruled({super.key, required this.child, this.onTap, this.selected, this.minHeight = 56});
  final Widget child;
  final VoidCallback? onTap;
  final bool? selected;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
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
