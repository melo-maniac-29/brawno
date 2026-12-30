/// The parts a page is built from.
library;

import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Whether the text is so large that side by side no longer works.
bool isBigText(BuildContext context) => MediaQuery.textScalerOf(context).scale(10) > 13;

/// Loads from the core and loads again when the data or settings change, when
/// the page or app comes back into view, or when [of] changes. The old content
/// stays while loading; a failure is shown in plain words.
class Loader<T> extends StatefulWidget {
  const Loader({
    super.key,
    required this.load,
    required this.builder,
    this.header,
    this.of,
    this.failed,
    this.part = false,
  });

  /// One part of a longer page: what did not load is said in a line.
  final bool part;
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  /// A failure said in the page's own way, instead of [ErrorNote].
  final Widget Function(String message, VoidCallback again)? failed;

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

  /// The error is a sentence a person can act on.
  var _plain = false;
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
    var plain = false;
    try {
      data = (await widget.load(),);
    } on Object catch (e) {
      debugPrint('Not loaded: $e');
      error = errorText(e);
      plain = e is Plain;
    }
    // A later load has the newer answer.
    if (!mounted || mine != _latest) return;
    setState(() {
      _data = data ?? _data;
      _error = error;
      _plain = plain;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_error == null && _data != null) return widget.builder(context, _data!.$1);
    if ((_error, widget.failed) case (final error?, final failed?)) return failed(error, _load);
    if (_error == null || _plain || widget.part) return _inPart();
    // A whole page has its button at the bottom, where every page has its main one.
    return LayoutBuilder(
      builder: (context, size) => size.hasBoundedHeight
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?widget.header,
                const Expanded(child: SingleChildScrollView(child: _NotLoaded())),
                Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: _again()),
              ],
            )
          : _inPart(),
    );
  }

  Widget _again() => BigButton('Try again', _load, kind: BigKind.second);

  /// Shrunk to what it holds, so it can also be one part of a longer page.
  Widget _inPart() {
    return ListView(
      shrinkWrap: true,
      children: [
        ?widget.header,
        if (_error == null)
          const _Waiting()
        else if (_plain)
          ErrorNote(_error!, _load)
        else if (widget.part)
          ErrorNote('That did not load.', _load)
        else ...[
          const _NotLoaded(),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: _again()),
        ],
      ],
    );
  }
}

/// Nothing for a moment, then one quiet line.
class _Waiting extends StatefulWidget {
  const _Waiting();

  @override
  State<_Waiting> createState() => _WaitingState();
}

class _WaitingState extends State<_Waiting> {
  Timer? _wait;
  var _long = false;

  @override
  void initState() {
    super.initState();
    _wait = Timer(const Duration(milliseconds: 300), () => setState(() => _long = true));
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _long
      ? Padding(
          padding: const EdgeInsets.all(24),
          child: Text('One moment', style: AppType.text.copyWith(color: context.colors.dim)),
        )
      : const SizedBox.shrink();
}

class _NotLoaded extends StatelessWidget {
  const _NotLoaded();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 20,
      children: [
        Lean('That did not load', AppType.day, header: true),
        Text('Your workouts are safe on this phone.', style: AppType.say),
      ],
    ),
  );
}

/// What went wrong with one part of a page, and another go.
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
        Text(message, style: AppType.text),
        QuietAction('Try again', onRetry),
      ],
    ),
  );
}

/// A page that spreads [children] down the screen, and scrolls when they need more than it has.
class FillScroll extends StatelessWidget {
  const FillScroll({super.key, required this.children, this.end = false});
  final List<Widget> children;

  /// Keeps them together at the bottom instead of spread out.
  final bool end;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, size) => SingleChildScrollView(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: size.maxHeight),
        child: Column(
          mainAxisAlignment: end ? MainAxisAlignment.end : MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}

/// The top of a tab or a page: its title leaning like the logo, at most one
/// action beside it, and on a page over another the way back before it.
class PageTop extends StatelessWidget {
  const PageTop({super.key, this.title, this.action, this.back = false});
  final String? title;
  final Widget? action;
  final bool back;

  @override
  Widget build(BuildContext context) {
    final words = title == null
        ? null
        : Semantics(header: true, child: Text(title!, style: Theme.of(context).textTheme.headlineMedium));
    return Padding(
      padding: EdgeInsets.fromLTRB(back ? 8 : 24, 8, 12, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56, minWidth: double.infinity),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            if (back)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const BackArrow(),
                  if (words != null) Flexible(child: words),
                ],
              )
            else
              ?words,
            ?action,
          ],
        ),
      ),
    );
  }
}

class BackArrow extends StatelessWidget {
  const BackArrow({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Back',
    color: context.colors.ink,
    icon: const Icon(Icons.chevron_left, size: 28),
    onPressed: () => Navigator.maybePop(context),
  );
}

/// The two ways out of a form: leave it, or keep what was made.
class TopBar extends StatelessWidget {
  const TopBar({super.key, required this.left, this.right});
  final Widget left;
  final Widget? right;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
    child: SizedBox(
      width: double.infinity,
      // Large words put one under the other.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        children: [left, ?right],
      ),
    ),
  );
}

/// A page opened over the tabs.
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.top, required this.child, this.foot});
  final Widget top;
  final Widget child;

  /// The button at the bottom. A note stands above it.
  final Widget? foot;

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
    bottomNavigationBar: foot == null
        ? null
        : SafeArea(
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), child: foot),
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

/// A full-width row, under a hairline unless [line] is false.
class Ruled extends StatelessWidget {
  const Ruled({super.key, required this.child, this.onTap, this.selected, this.line = true, this.minHeight = 56});
  final Widget child;
  final VoidCallback? onTap;
  final bool? selected;
  final bool line;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final row = Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      decoration: line
          ? BoxDecoration(
              border: Border(top: BorderSide(color: context.colors.line)),
            )
          : null,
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

/// A setting that is on or off. The whole row switches it.
class SwitchRow extends StatelessWidget {
  const SwitchRow(this.label, {super.key, required this.value, required this.onChanged, this.under});
  final String label;
  final String? under;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      toggled: value,
      child: InkWell(
        onTap: () => onChanged(!value),
        child: Ruled(
          line: false,
          minHeight: 72,
          child: Row(
            spacing: 16,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: AppType.weight(650, 17)),
                    if (under != null) Text(under!, style: AppType.small.copyWith(color: context.colors.dim)),
                  ],
                ),
              ),
              SlantSwitch(value),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A label above the field it names.
class Labelled extends StatelessWidget {
  const Labelled(this.label, {super.key, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 8),
        child: ExcludeSemantics(child: Text(label, style: Theme.of(context).textTheme.titleSmall)),
      ),
      Semantics(label: label, child: child),
    ],
  );
}

/// A few options side by side on one strip, the chosen one a solid block.
class Segmented<T> extends StatelessWidget {
  const Segmented(this.options, this.chosen, this.onChoose, {super.key, this.columns});
  final Map<T, String> options;
  final T chosen;
  final ValueChanged<T> onChoose;

  /// How many to a row; by default all, or one when large text has three or more.
  final int? columns;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final perRow = columns ?? (isBigText(context) && options.length > 2 ? 1 : options.length);
    const sharp = BorderRadius.all(Radius.circular(3));
    Widget option(MapEntry<T, String> o) {
      final selected = o.key == chosen;
      return Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          onTap: () => onChoose(o.key),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.all(4),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: selected ? c.ink : null, borderRadius: sharp),
            child: Text(
              o.value,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium!
                  .copyWith(color: selected ? c.bg : c.ink, fontWeight: selected ? FontWeight.w700 : null),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(color: c.up2, borderRadius: sharp),
      child: Column(
        children: [
          for (var row = 0; row < options.length; row += perRow)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final o in options.entries.skip(row).take(perRow)) Expanded(child: option(o))],
              ),
            ),
        ],
      ),
    );
  }
}
