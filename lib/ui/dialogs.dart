/// Questions, choices and messages shown over a page.
library;

import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Says what went wrong.
void showError(BuildContext context, Object error) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(error))));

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

/// Asks before something that cannot be taken back.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  String? body,
  required String action,
  String cancel = 'Cancel',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: body == null ? null : Text(body),
        actionsOverflowButtonSpacing: 8,
        actions: [
          TextAction(cancel, () => Navigator.pop(context, false)),
          const SizedBox(width: 16),
          TextAction(action, () => Navigator.pop(context, true)),
        ],
      ),
    ) ??
    false;

/// A sheet over the lower part of the page.
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
  // The button that opened it was about here; a double tap must not press what took its place.
  builder: (context) => Settle(child: SafeArea(child: builder(context))),
);

/// The name of a sheet and a line about it.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, this.about});
  final String title;
  final String? about;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: Theme.of(context).textTheme.headlineMedium!.copyWith(fontSize: 22)),
        ),
        if (about != null) Text(about!, style: TextStyle(color: context.colors.dim)),
      ],
    ),
  );
}

/// One thing to do, with its sign.
class SheetOption extends StatelessWidget {
  const SheetOption(this.icon, this.label, this.onTap, {super.key, this.under, this.selected});
  final IconData? icon;

  /// One of several to choose between: whether it is the one now.
  final bool? selected;
  final String label;
  final String? under;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: icon == null ? 48 : 60,
        selected: selected,
        onTap: onTap,
        child: Row(
          spacing: 16,
          children: [
            if (icon != null) Icon(icon, size: 22),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: selected == false ? text.bodyLarge : text.titleSmall),
                  if (under != null) Text(under!, style: text.bodySmall!.copyWith(color: context.colors.dim)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A few things to do, under [title]. The one chosen is the answer.
Future<T?> chooseOption<T>(
  BuildContext context, {
  required String title,
  String? about,
  required List<(T, IconData?, String, String?)> options,
  T? current,
}) => openSheet<T>(
  context,
  (context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SheetTitle(title, about: about),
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

/// A short note at the bottom of the page about what was just done.
void showNote(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Asks for a name, starting with [name]. Null when cancelled.
Future<String?> askName(BuildContext context, {required String title, required String name}) async {
  var typed = name;
  final kept = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: TextFormField(
        initialValue: name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        inputFormatters: [LengthLimitingTextInputFormatter(80)],
        onChanged: (text) => typed = text,
        onFieldSubmitted: (_) => Navigator.pop(context, true),
      ),
      actionsOverflowButtonSpacing: 8,
      actions: [
        TextAction('Cancel', () => Navigator.pop(context, false)),
        const SizedBox(width: 16),
        TextAction('Save', () => Navigator.pop(context, true)),
      ],
    ),
  );
  return kept == true ? typed.trim() : null;
}
