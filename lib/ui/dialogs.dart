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
          TextAction(action, () => Navigator.pop(context, true), danger: true),
        ],
      ),
    ) ??
    false;

/// A bottom sheet with one row per choice. Those in [danger] are written in red.
Future<T?> choose<T>(
  BuildContext context,
  String? title,
  List<(String, T)> options, {
  T? current,
  Set<T> danger = const {},
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) SectionTitle(title),
          for (final (label, value) in options)
            Ruled(
              selected: current == null ? null : value == current,
              line: false,
              minHeight: 48,
              onTap: () => Navigator.pop(context, value),
              child: Text(
                label,
                style: TextStyle(
                  color: danger.contains(value) ? context.colors.hotText : null,
                  fontWeight: value == current ? FontWeight.w700 : null,
                ),
              ),
            ),
        ],
      ),
    ),
  ),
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
