/// Questions, choices and messages shown over a page.
library;

import 'dart:async';

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Says what went wrong.
void showError(BuildContext context, Object error) => showNote(ScaffoldMessenger.of(context), errorText(error));

/// Runs a change, saying why if the core refuses it.
Future<bool> attempt(BuildContext context, Future<void> Function() change) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await change();
    return true;
  } on Object catch (e) {
    showNote(messenger, errorText(e));
    return false;
  }
}

/// Asks before something is done: true only for [action]. Back and a tap outside keep everything.
///
/// What [takes] something away is never the bright button. Where it could take away years of training
/// ([grave]), keeping is the bright one and [action] is only words. Words in [body] between `**` are
/// bold.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? body,
  required String action,
  String cancel = 'Keep it',
  bool takes = true,
  bool grave = false,
}) async =>
    await openSheet<bool>(context, (context) {
      Widget read(double order, Widget child) => Semantics(sortKey: OrdinalSortKey(order), child: child);
      void answer(bool yes) => Navigator.pop(context, yes);
      final asked = read(0, _Asked(title, body));
      // The bright answer is the band at the foot, with the other one calm over it. The band is read first.
      if (grave || !takes) {
        return SheetScroll(
          padding: const EdgeInsets.only(top: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              asked,
              const SizedBox(height: 16),
              read(
                1,
                grave
                    ? sheetFoot(BigButton(cancel, () => answer(false), glyph: null), [
                        QuietAction(action, () => answer(true), centred: true),
                      ])
                    : sheetFoot(BigButton(action, () => answer(true)), [
                        QuietAction(cancel, () => answer(false), centred: true),
                      ]),
              ),
            ],
          ),
        );
      }
      // What takes something away is a quiet button, and the answer that keeps is read first.
      return SingleChildScrollView(
        padding: const EdgeInsets.only(top: 24, bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            asked,
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: read(2, BigButton(action, () => answer(true), kind: BigKind.second)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: read(1, Center(child: QuietAction(cancel, () => answer(false), centred: true))),
            ),
          ],
        ),
      );
    }) ??
    false;

/// The title and sentences of a question.
class _Asked extends StatelessWidget {
  const _Asked(this.title, this.body);
  final String title;
  final String? body;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Headline(title, AppType.sheet, header: true),
        for (final paragraph in body?.split('\n\n') ?? const <String>[])
          Text.rich(
            TextSpan(
              children: [
                for (final (i, words) in paragraph.split('**').indexed)
                  TextSpan(text: words, style: i.isOdd ? AppType.weight(600, 17) : null),
              ],
            ),
            style: AppType.text,
          ),
      ],
    ),
  );
}

/// A sheet over the lower part of the page.
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  sheetAnimationStyle: AnimationStyle(duration: motion(context, 280)),
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
  // The button that opened it was about here; a double tap must not press what took its place.
  builder: (context) => Settle(
    child: SafeArea(
      // The grip, in the room each sheet leaves over its title.
      child: Stack(
        children: [
          builder(context),
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: SizedBox(
                  width: 36,
                  height: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: context.colors.line, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  ),
);

/// The name of a sheet and a line about it.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.about});
  final String title;
  final String? about;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        Headline(title, AppType.sheet, header: true),
        if (about != null) Text(about!, style: AppType.text.copyWith(color: context.colors.dim)),
      ],
    ),
  );
}

/// One thing to do, with its sign. The one in use of several has the slanted mark.
class SheetOption extends StatelessWidget {
  const SheetOption(this.icon, this.label, this.onTap, {super.key, this.under, this.selected});
  final Glyphs? icon;

  /// One of several to choose between: whether it is the one now.
  final bool? selected;
  final String label;
  final String? under;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      selected: selected,
      child: SheetRow(
        onTap: onTap,
        minHeight: 48,
        child: Row(
          spacing: 16,
          children: [
            if (icon != null) Glyph(icon!, size: 22),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: AppType.weight(selected == false ? 400 : 500, 17)),
                  if (under != null) Text(under!, style: AppType.small.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
            if (selected == true) const ChosenMark(),
          ],
        ),
      ),
    ),
  );
}

/// A few things to do, under [title]. The one chosen is the answer. [shows] is what the choice is
/// about, drawn above the options.
Future<T?> chooseOption<T>(
  BuildContext context, {
  required String title,
  String? about,
  Widget? shows,
  required List<(T, Glyphs?, String, String?)> options,
  T? current,
}) => openSheet<T>(
  context,
  (context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title, about: about),
        ?shows,
        for (final (value, icon, label, under) in options)
          SheetOption(
            icon,
            label,
            () => Navigator.pop(context, value),
            under: under,
            selected: current == null ? null : value == current,
          ),
        const SizedBox(height: 16),
      ],
    ),
  ),
);

/// [chooseOption] for plain names, with the one chosen now marked.
Future<T?> choose<T>(BuildContext context, String title, List<(String, T)> options, {T? current}) => chooseOption<T>(
  context,
  title: title,
  current: current,
  options: [for (final (label, value) in options) (value, null, label, null)],
);

/// A short note at the bottom of the page about what was just done, one at a time. With a screen
/// reader it stays until the next tap, and what is given back completes when it has gone; else it
/// goes by itself and nothing is given back. [undo] takes it back. With [only], the note goes as soon as
/// its `holds` says, after one of its `changes`, that undoing is no longer right.
Future<void>? showNote(
  ScaffoldMessengerState messenger,
  String text, {
  VoidCallback? undo,
  ({Listenable changes, Future<bool> Function() holds})? only,
}) {
  final stays = MediaQuery.accessibleNavigationOf(messenger.context);
  messenger.hideCurrentSnackBar();
  final words = ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 28),
    child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: Text(text)),
  );
  final note = messenger.showSnackBar(
    SnackBar(
      // At least 56 high, with the padding of the bar.
      content: only == null ? words : _WhileItHolds(only, child: words),
      duration: const Duration(seconds: 6),
      persist: stays,
      action: undo == null ? null : SnackBarAction(label: 'Undo', onPressed: undo),
    ),
  );
  if (!stays) return null;
  void tapped(PointerEvent event) {
    if (event is PointerUpEvent) note.close();
  }

  // From the next pointer on: not the tap that showed it.
  final router = GestureBinding.instance.pointerRouter;
  scheduleMicrotask(() => router.addGlobalRoute(tapped));
  return note.closed.then<void>((_) => scheduleMicrotask(() => router.removeGlobalRoute(tapped)));
}

/// The words of a note that goes when what it offers no longer holds. It listens only while the
/// note is on screen, so it can only take that one away.
class _WhileItHolds extends StatefulWidget {
  const _WhileItHolds(this.only, {required this.child});
  final ({Listenable changes, Future<bool> Function() holds}) only;
  final Widget child;

  @override
  State<_WhileItHolds> createState() => _WhileItHoldsState();
}

class _WhileItHoldsState extends State<_WhileItHolds> {
  @override
  void initState() {
    super.initState();
    widget.only.changes.addListener(_look);
    _look();
  }

  @override
  void dispose() {
    widget.only.changes.removeListener(_look);
    super.dispose();
  }

  Future<void> _look() async {
    final holds = await widget.only.holds();
    if (!holds && mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Asks for a name in a sheet above the keyboard, starting with [name]. Null when closed.
Future<String?> askName(BuildContext context, {required String title, required String name}) =>
    openSheet<String>(context, (_) => _Name(title, name));

class _Name extends StatefulWidget {
  const _Name(this.title, this.name);
  final String title, name;

  @override
  State<_Name> createState() => _NameState();
}

class _NameState extends State<_Name> {
  late final _text = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() => Navigator.pop(context, _text.text.trim());

  @override
  Widget build(BuildContext context) => SheetScroll(
    padding: EdgeInsets.only(top: 24, bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
          child: Headline(widget.title, AppType.sheet, header: true),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _text,
            autofocus: true,
            style: AppType.list,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(80)],
            onSubmitted: (_) => _save(),
          ),
        ),
        const SizedBox(height: 16),
        sheetFoot(BigButton('Save', _save)),
      ],
    ),
  );
}
