import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/widgets.dart';

/// Good form and each common mistake of [exercise], in a sideways row of
/// buttons. Nothing for a movement without mistakes.
class FormChoices extends StatefulWidget {
  const FormChoices(this.exercise, {super.key, required this.chosen, required this.onChoose});
  final Exercise exercise;

  /// Id of the mistake shown, or null for good form.
  final String? chosen;
  final ValueChanged<String?> onChoose;

  @override
  State<FormChoices> createState() => _FormChoicesState();
}

class _FormChoicesState extends State<FormChoices> {
  late var _mistakes = widget.exercise.mistakes;

  @override
  void initState() {
    super.initState();
    _borrow();
  }

  @override
  void didUpdateWidget(FormChoices old) {
    super.didUpdateWidget(old);
    if (old.exercise.id == widget.exercise.id) return;
    _mistakes = widget.exercise.mistakes;
    _borrow();
  }

  /// A custom exercise has no mistakes of its own; the movement it borrows does.
  Future<void> _borrow() async {
    final Exercise(:id, :custom, :clipId) = widget.exercise;
    if (!custom || clipId == null) return;
    try {
      final source = await store.exercise(id: clipId);
      if (mounted && id == widget.exercise.id) setState(() => _mistakes = source.mistakes);
    } on Object {
      // Good form still plays without them.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mistakes.isEmpty) return const SizedBox.shrink();
    Widget choice(String label, String? mistake) =>
        SlantButton(label, () => widget.onChoose(mistake), chosen: widget.chosen == mistake, small: true);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Row(children: [choice('Good form', null), for (final m in _mistakes) choice(m.label, m.id)]),
    );
  }
}
