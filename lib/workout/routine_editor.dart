import 'package:fit_app/app.dart';
import 'package:fit_app/library/how.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/rows.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/routine_draft.dart';
import 'package:fit_app/workout/routine_exercise_editor.dart';
import 'package:fit_app/workout/sections.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

/// Makes a new workout, or changes the one with [id]. It comes back with the id of the saved
/// workout, or with nothing when left.
class RoutineEditor extends StatefulWidget {
  const RoutineEditor({super.key, this.id}) : draft = null, lookUp = null;

  /// The same editor for a workout that is not saved here, a client's: it comes back with the
  /// changed one, or nothing. [lookUp] finds its exercises.
  const RoutineEditor.of(Routine this.draft, {super.key, required Future<Exercise> Function(String id) this.lookUp})
    : id = null;
  final int? id;
  final Routine? draft;
  final Future<Exercise> Function(String id)? lookUp;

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
      Future<Exercise> find(String id) => widget.lookUp?.call(id) ?? store.exercise(id: id);
      if (id != null) {
        routine = (await store.routines()).firstWhere(
          (r) => r.id == id,
          orElse: () => throw StateError('That workout does not exist'),
        );
      }
      if (routine != null) {
        _name.text = routine.name;
        for (final e in routine.exercises) {
          _entries.add(
            ExerciseDraft(
              await find(e.exerciseId),
              [for (final s in e.sets) SetDraft.of(s)],
              notes: e.notes,
              alternatives: [for (final a in e.alternatives) await find(a)],
              section: e.section,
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
    if (_saving) return;
    _saving = true;
    final routine = Routine(
      id: widget.draft?.id ?? widget.id ?? 0,
      name: _name.text.trim(),
      exercises: [
        for (final e in _entries)
          RoutineExercise(
            exerciseId: e.exercise.id,
            section: e.section,
            notes: e.notes.trim(),
            sets: [for (final s in e.sets) s.planned],
            alternatives: [for (final a in e.alternatives) a.id],
          ),
      ],
    );
    if (widget.draft != null) return Navigator.pop(context, routine);
    var id = 0;
    final saved = await attempt(context, () async => id = await store.saveRoutine(routine: routine));
    _saving = false;
    if (!saved) return;
    if (mounted) Navigator.pop(context, id);
    dataChanged.value++;
  }

  Future<void> _leave() async {
    final leave = await confirm(
      context,
      title: 'Leave without saving?',
      body: 'This workout stays as it was.',
      action: 'Leave',
      cancel: 'Go on with it',
    );
    if (leave && mounted) Navigator.pop(context);
  }

  /// The three parts: a heading where there is something under it, the exercises, and where to add.
  List<Object> _rows() => [
    for (final section in Section.values) ...[
      section,
      for (final e in _entries)
        if (e.section == section) e,
      (add: section),
    ],
  ];

  /// An exercise takes the part whose heading it lands under. Above the first is the warm-up.
  void _move(int from, int to) {
    final rows = _rows();
    if (rows[from] is! ExerciseDraft) return;
    rows.insert(to, rows.removeAt(from));
    _change(() {
      _entries.clear();
      var section = Section.warmUp;
      for (final row in rows) {
        if (row is Section) section = row;
        if (row is ExerciseDraft) _entries.add(row..section = section);
      }
    });
  }

  ExerciseDraft? _beside(ExerciseDraft entry, int by) {
    final part = [
      for (final e in _entries)
        if (e.section == entry.section) e,
    ];
    final to = part.indexOf(entry) + by;
    return to < 0 ? null : part.elementAtOrNull(to);
  }

  /// One place up or down among those of its part.
  void _nudge(ExerciseDraft entry, int by) {
    final beside = _beside(entry, by);
    if (beside == null) return;
    final other = _entries.indexOf(beside);
    final at = _entries.indexOf(entry);
    _change(() {
      _entries[at] = beside;
      _entries[other] = entry;
    });
  }

  /// What an added exercise asks at first: three sets to work through, or one go of a warm-up or a
  /// stretch.
  static List<SetDraft> _fresh(Exercise e, Section section) {
    if (section == Section.workout) {
      return [for (var i = 0; i < 3; i++) SetDraft(type: SetType.normal, rest: settings.value.restS)];
    }
    final seconds = switch (e.kind) {
      Kind.distanceDuration => 300,
      Kind.duration => 30,
      _ => null,
    };
    return [SetDraft(type: SetType.normal, rest: 0, duration: seconds, reps: seconds == null ? 10 : null)];
  }

  Future<void> _add(Section section) async {
    final ids = await pickExercises(context);
    if (ids.isEmpty || !mounted) return;
    await attempt(context, () async {
      final added = [for (final id in ids) await store.exercise(id: id)];
      _change(() {
        for (final e in added) {
          _entries.add(ExerciseDraft(e, _fresh(e, section), section: section));
        }
      });
    });
  }

  Future<void> _open(ExerciseDraft entry) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SetsPage(
        entry,
        name: nameAmong(entry.exercise, _entries.map((e) => e.exercise)),
        onChange: _change,
        onRemove: () => _change(() => _entries.remove(entry)),
        onEarlier: _beside(entry, -1) == null ? null : () => _nudge(entry, -1),
        onLater: _beside(entry, 1) == null ? null : () => _nudge(entry, 1),
        weights: widget.draft == null,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) _leave();
    },
    child: SubPage(
      top: const PageHead(),
      foot: _loading || _error != null
          ? null
          // Where there is nothing yet, adding is the thing to do.
          : _entries.isNotEmpty
          ? BigButton('Save', _save)
          : Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                BigButton('Add an exercise', () => _add(Section.workout)),
                BigButton('Save', _save, kind: BigKind.second),
              ],
            ),
      child: _body(context),
    ),
  );

  Widget _body(BuildContext context) {
    if (_loading) return const SizedBox();
    if (_error != null) return Say(_error!);
    final rows = _rows();
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.only(bottom: 16),
      header: Padding(
        padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Headline(
              widget.id == null && widget.draft == null ? 'New workout' : 'Change workout',
              AppType.question,
              header: true,
            ),
            if (_entries.isEmpty)
              Text(
                'Give it a name, then add the exercises you want to do. Each starts with 3 sets, '
                'and you can change that.',
                style: AppType.say,
              ),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              style: AppType.weight(600, 20),
              onChanged: (_) => _change(() {}),
              decoration: const InputDecoration(labelText: 'Name', helperText: 'Like Arms day'),
            ),
          ],
        ),
      ),
      itemCount: rows.length,
      onReorderItem: _move,
      itemBuilder: (context, i) => switch (rows[i]) {
        final Section section => Column(
          key: ValueKey(section),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(section == Section.workout ? 'Exercises' : sectionName(section)),
            if (section == Section.workout && _entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Text('None yet.', style: AppType.small.copyWith(color: context.colors.dim)),
              ),
          ],
        ),
        final ExerciseDraft entry => _exercise(context, entry, i),
        (add: final Section section) => Padding(
          key: ValueKey('add $section'),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
          child: switch (section) {
            // With nothing yet it is the button at the bottom.
            Section.workout =>
              _entries.isEmpty
                  ? const SizedBox.shrink()
                  : BigButton('Add an exercise', () => _add(section), kind: BigKind.second),
            _ => Align(
              alignment: Alignment.centerLeft,
              child: QuietAction(section == Section.warmUp ? 'Add a warm-up' : 'Add a stretch', () => _add(section)),
            ),
          },
        ),
        _ => throw StateError('No such row'),
      },
    );
  }

  Widget _exercise(BuildContext context, ExerciseDraft entry, int index) {
    final dim = context.colors.dim;
    return Material(
      key: entry.key,
      color: context.colors.bg,
      // One node, so the actions are read with the name of the exercise.
      child: MergeSemantics(
        child: Semantics(
          customSemanticsActions: {
            const CustomSemanticsAction(label: 'Move up'): () => _nudge(entry, -1),
            const CustomSemanticsAction(label: 'Move down'): () => _nudge(entry, 1),
          },
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 24, right: 8),
                  child: PictureRow(
                    nameAmong(entry.exercise, _entries.map((e) => e.exercise)),
                    picture: ExerciseImage(pictureId(entry.exercise), height: PictureRow.round),
                    under: entry.line,
                    forward: true,
                    onTap: () => _open(entry),
                  ),
                ),
              ),
              ExcludeSemantics(
                child: ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox.square(dimension: 48, child: Glyph(Glyphs.drag, color: dim)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
