import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/routine_exercise_editor.dart';
import 'package:material_ui/material_ui.dart';

/// What the editor hands back: the routine as saved or changed, or null for one to leave out.
/// Nothing at all comes back when it was cancelled.
typedef Edited = (Routine?,);

/// Makes a new routine, or changes the one with [id], or changes a [draft] without saving it.
class RoutineEditor extends StatefulWidget {
  const RoutineEditor({super.key, this.id, this.draft});
  final int? id;
  final Routine? draft;

  @override
  State<RoutineEditor> createState() => _RoutineEditorState();
}

class _RoutineEditorState extends State<RoutineEditor> {
  final _name = TextEditingController();
  final _entries = <ExerciseDraft>[];
  var _loading = true;
  String? _error;
  var _changed = false;
  var _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.id;
    try {
      var routine = widget.draft;
      if (id != null) {
        routine = (await store.routines()).firstWhere(
          (r) => r.id == id,
          orElse: () => throw StateError('That routine does not exist'),
        );
      }
      if (routine != null) {
        _name.text = routine.name;
        for (final e in routine.exercises) {
          _entries.add(
            ExerciseDraft(
              await store.exercise(id: e.exerciseId),
              [for (final s in e.sets) SetDraft.of(s)],
              notes: e.notes,
              alternatives: [for (final a in e.alternatives) await store.exercise(id: a)],
            ),
          );
        }
      }
    } on Object catch (e) {
      _error = errorText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  void _change(VoidCallback change) => setState(() {
    change();
    _changed = true;
  });

  Future<void> _save() async {
    final upsideDown = _entries.any(
      (e) => e.sets.any((s) => s.repsMax != null && (s.reps == null || s.repsMax! < s.reps!)),
    );
    if (upsideDown) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('A rep range needs a first number that is not more than the last.')));
      return;
    }
    if (_saving) return;
    _saving = true;
    final routine = Routine(
      id: widget.id ?? 0,
      name: _name.text.trim(),
      exercises: [
        for (final e in _entries)
          RoutineExercise(
            exerciseId: e.exercise.id,
            notes: e.notes.trim(),
            sets: [for (final s in e.sets) s.planned],
            alternatives: [for (final a in e.alternatives) a.id],
          ),
      ],
    );
    final draft = widget.draft != null;
    final saved = await attempt(
      context,
      () async => draft ? await store.checkRoutine(routine: routine) : await store.saveRoutine(routine: routine),
    );
    _saving = false;
    if (!saved) return;
    if (mounted) Navigator.pop<Edited>(context, (routine,));
    if (!draft) dataChanged.value++;
  }

  Future<void> _leave() async {
    final discard = await confirm(
      context,
      title: 'Discard changes?',
      body: 'This routine stays as it was.',
      action: 'Discard',
      cancel: 'Keep editing',
    );
    if (discard && mounted) Navigator.pop(context);
  }

  Future<void> _add() async {
    final ids = await pickExercises(context);
    if (ids.isEmpty || !mounted) return;
    await attempt(context, () async {
      final added = [for (final id in ids) await store.exercise(id: id)];
      _change(() {
        for (final e in added) {
          _entries.add(
            ExerciseDraft(e, [for (var i = 0; i < 3; i++) SetDraft(type: SetType.normal, rest: settings.value.restS)]),
          );
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopBar(
              left: TextAction('Cancel', () => Navigator.maybePop(context)),
              right: TextAction(
                widget.draft == null ? 'Save' : 'Done',
                _loading || _error != null ? null : _save,
                end: true,
              ),
            ),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    ),
  );

  Widget _body(BuildContext context) {
    if (_loading) return const SizedBox();
    if (_error != null) return Say(_error!);
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
        child: TextField(
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          style: Theme.of(context).textTheme.titleMedium!.copyWith(fontSize: 22, fontWeight: FontWeight.w700),
          onChanged: (_) => _change(() {}),
          decoration: const InputDecoration(hintText: 'Routine name'),
        ),
      ),
      footer: Ruled(
        line: false,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 16,
            children: [
              TextAction('Add exercises', _add),
              if (widget.draft != null)
                TextAction('Leave out this routine', () => Navigator.pop<Edited>(context, (null,)), end: true),
            ],
          ),
        ),
      ),
      itemCount: _entries.length,
      onReorderItem: (from, to) => _change(() => _entries.insert(to, _entries.removeAt(from))),
      itemBuilder: (context, i) {
        final entry = _entries[i];
        return RoutineExerciseEditor(
          entry,
          key: entry.key,
          index: i,
          onChange: _change,
          onToggle: () => setState(() => entry.open = !entry.open),
          onRemove: () => _change(() => _entries.remove(entry)),
        );
      },
    );
  }
}
