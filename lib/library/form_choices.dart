import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// The right way and each common mistake of [exercise], a row each, the one the figure shows
/// marked. Nothing for a movement without mistakes.
class FormChoices extends StatefulWidget {
  const FormChoices(this.exercise, {super.key, required this.chosen, required this.onChoose});
  final Exercise exercise;

  /// Id of the mistake shown, or null for the right way.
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
      // The right way still plays without them.
    }
  }

  Widget _choice(String label, String? mistake) {
    final shown = widget.chosen == mistake;
    return SheetRow(
      minHeight: 48,
      onTap: () => widget.onChoose(mistake),
      child: Row(
        spacing: 16,
        children: [
          Expanded(child: Text(label, style: AppType.weight(shown ? 700 : 400, 16))),
          Semantics(
            label: shown ? 'shown' : '',
            child: shown ? const ChosenMark() : const SizedBox(width: 28, height: 10),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_mistakes.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
          child: Semantics(header: true, child: Text('Often done wrong', style: AppType.weight(600, 17))),
        ),
        _choice('The right way', null),
        for (final m in _mistakes) _choice(m.label, m.id),
      ],
    );
  }
}
