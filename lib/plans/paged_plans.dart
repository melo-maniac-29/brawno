import 'dart:async';

import 'package:fit_app/online/api.dart' show Problem;
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// The plans that fit [filter], a page at a time, after whatever leads the list.
class PagedPlans extends StatefulWidget {
  const PagedPlans({
    super.key,
    required this.filter,
    required this.row,
    this.leading = const [],
    this.empty,
    this.shrinkWrap = false,
    this.source,
    this.heading = 'Published by people',
    this.under,
    this.emptyAction,
    this.last,
    this.nobody,
  });

  /// Said where other people's plans would stand, when none of theirs came.
  final String? nobody;

  /// A line under [heading].
  final String? under;

  /// Under [empty].
  final Widget? emptyAction;

  /// After the last plan.
  final Widget? last;

  /// Over the first published plan.
  final String heading;

  /// Where to ask instead of [plans].
  final Plans? source;
  final PlanFilter filter;
  final Widget Function(PlanCard plan) row;

  /// Above the plans, scrolling with them.
  final List<Widget> leading;

  /// Shown when no plan fits.
  final String? empty;

  final bool shrinkWrap;

  @override
  State<PagedPlans> createState() => _PagedPlansState();
}

class _PagedPlansState extends State<PagedPlans> {
  /// The pages so far.
  final _plans = <PlanCard>[];
  final _seen = <String>{};

  /// Where the next page starts; null before the first one and after the last.
  String? _next;
  var _complete = false;
  var _loading = false;
  String? _failed;

  /// Why published plans are missing, under the ones that are here. Said quietly.
  String? _quiet;

  /// Goes up when the filter changes, so late answers are thrown away.
  var _asked = 0;

  @override
  void initState() {
    super.initState();
    _more();
  }

  @override
  void didUpdateWidget(PagedPlans old) {
    super.didUpdateWidget(old);
    if (old.filter == widget.filter) return;
    _asked++;
    _plans.clear();
    _seen.clear();
    _next = _failed = _quiet = null;
    _complete = _loading = false;
    _more();
  }

  Future<void> _more() async {
    if (_loading || _complete) return;
    final asked = _asked;
    final after = _next;
    _loading = true;
    _failed = _quiet = null;
    PlanResults? page;
    String? failed, quiet;
    try {
      page = await (widget.source ?? plans).find(widget.filter, after: after);
    } on Problem catch (e) {
      quiet = 'Published plans are not shown. ${e.sentence}';
    } on Object catch (e) {
      failed = errorText(e);
    }
    if (!mounted || asked != _asked) return;
    setState(() {
      _loading = false;
      _failed = failed;
      _quiet = quiet;
      if (page == null) return;
      // A list that grew meanwhile may send a plan again.
      _plans.addAll(page.plans.where((p) => _seen.add(p.id)));
      _next = page.next;
      // The same place again would be asked for ever.
      _complete = page.next == null || page.next == after;
    });
  }

  @override
  Widget build(BuildContext context) {
    final leading = widget.leading;
    // The published plans come after the shipped ones, under their own name.
    final published = _plans.indexWhere((p) => p.published != null);
    return ListView.builder(
      shrinkWrap: widget.shrinkWrap,
      itemCount: leading.length + _plans.length + 1,
      itemBuilder: (context, i) {
        if (i < leading.length) return leading[i];
        if (i - leading.length < _plans.length) {
          final plan = _plans[i - leading.length];
          final row = widget.row(plan);
          return KeyedSubtree(
            key: ValueKey(plan.id),
            child: i - leading.length != published
                ? row
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SectionTitle(widget.heading),
                      if (widget.under case final under?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                          child: Text(under, style: TextStyle(color: context.colors.dim)),
                        ),
                      row,
                    ],
                  ),
          );
        }
        return _end();
      },
    );
  }

  /// What follows the last plan. Coming into view, it asks for the next page.
  Widget _end() {
    final published = _plans.indexWhere((p) => p.published != null);
    if (_quiet case final reason?) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(reason, style: TextStyle(color: context.colors.dim)),
            TextAction('Try again', () => setState(() => unawaited(_more()))),
          ],
        ),
      );
    }
    if (_failed case final reason?) {
      // Asking again clears the reason at once; the answer comes later.
      return ErrorNote(
        reason,
        () => setState(() {
          unawaited(_more());
        }),
      );
    }
    if (!_complete && !_loading) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _more() : null);
    if (!_complete) {
      return Padding(
        padding: const EdgeInsets.all(24),
        child: Text('Loading…', style: TextStyle(color: context.colors.dim)),
      );
    }
    final after = <Widget>[
      if (_plans.isEmpty && widget.empty != null) ...[
        Say(widget.empty!),
        if (widget.emptyAction case final action?)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Align(alignment: Alignment.centerLeft, child: action),
          ),
      ],
      // Not where nothing at all fits: that is said above.
      if (_plans.isNotEmpty && published < 0 && widget.source != null && widget.nobody != null) ...[
        SectionTitle(widget.heading),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(widget.nobody!, style: TextStyle(color: context.colors.dim)),
        ),
      ],
      ?widget.last,
      const SizedBox(height: 24),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: after);
  }
}
