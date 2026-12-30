import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

const _kinds = [
  ('Weight', Kind.weightReps),
  ('Reps only', Kind.bodyweightReps),
  ('Time', Kind.duration),
  ('Added weight', Kind.bodyweightAdded),
  ('Assisted', Kind.bodyweightAssisted),
  ('Distance', Kind.distanceDuration),
];

const _muscles = [
  'Chest', 'Lats', 'Upper Back', 'Lower Back', 'Traps', 'Front Delts', 'Side Delts', 'Rear Delts', //
  'Biceps', 'Triceps', 'Forearms', 'Core', 'Obliques', 'Quads', 'Glutes', 'Hamstrings', 'Calves',
  'Adductors', 'Abductors', 'Hip Flexors', 'Tibialis', 'Neck',
];

Set<String> _words(String name) => name.toLowerCase().split(RegExp('[^a-z0-9]+')).where((w) => w.length > 2).toSet();

class NewExercisePage extends StatefulWidget {
  const NewExercisePage({super.key});

  @override
  State<NewExercisePage> createState() => _NewExercisePageState();
}

class _NewExercisePageState extends State<NewExercisePage> {
  final _name = TextEditingController();
  var _kind = Kind.weightReps;
  var _muscle = 'Chest';
  Exercise? _movement;
  var _catalogue = <Exercise>[];
  var _saving = false;

  @override
  void initState() {
    super.initState();
    // After the first frame, when a failure can be shown.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    await attempt(context, () async {
      final all = await store.exercises(search: '');
      if (mounted) setState(() => _catalogue = [...all.where((e) => !e.custom && hasClip(e.clipId))]);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Three movements for the same muscle, those closest to the name first.
  List<Exercise> get _suggested {
    final wanted = _words(_name.text);
    int shared(Exercise e) => _words(e.name).intersection(wanted).length;
    final same = _catalogue.where((e) => mainMuscle(e) == _muscle).toList()
      ..sort((a, b) {
        final closer = shared(b) - shared(a);
        return closer != 0 ? closer : a.name.length - b.name.length;
      });
    final three = same.take(3).toList();
    final chosen = _movement;
    if (chosen == null || three.any((e) => e.id == chosen.id)) return three;
    return [chosen, ...three.take(2)];
  }

  Future<void> _save() async {
    if (_saving) return;
    _saving = true;
    final saved = await attempt(context, () async {
      await store.createExercise(
        new_: NewExercise(name: _name.text, kind: _kind, muscle: _muscle, clipId: _movement?.clipId),
      );
    });
    _saving = false;
    if (!saved) return;
    dataChanged.value++;
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopBar(
              left: SlantButton('Cancel', () => Navigator.pop(context)),
              right: SlantButton('Save', _save, chosen: true),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                children: [
                  Text('New exercise', style: text.headlineLarge),
                  Labelled(
                    'Name',
                    child: TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const _Label('What do you log?'),
                  Segmented(
                    {for (final (label, kind) in _kinds) kind: label},
                    _kind,
                    (kind) => setState(() => _kind = kind),
                    columns: isBigText(context) ? 1 : 3,
                  ),
                  const _Label('Main muscle'),
                  TextButton(
                    onPressed: () async {
                      final muscle = await choose(context, 'Main muscle', [
                        for (final m in _muscles) (muscleName(m), m),
                      ], current: _muscle);
                      if (muscle != null) setState(() => _muscle = muscle);
                    },
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.centerLeft,
                      backgroundColor: c.up2,
                      foregroundColor: c.ink,
                      textStyle: text.bodyLarge,
                      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(3))),
                    ),
                    child: Text(muscleName(_muscle)),
                  ),
                  const _Label('Borrow a 3D movement'),
                  Text('Pick the closest one, or leave it empty.', style: text.bodySmall!.copyWith(color: c.dim)),
                  const SizedBox(height: 8),
                  Row(spacing: 8, children: [for (final e in _suggested) Expanded(child: _movementBox(context, e))]),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextAction('Choose another', () async {
                      final ids = await pickExercises(context, single: true);
                      if (ids.isEmpty || !context.mounted) return;
                      await attempt(context, () async {
                        final picked = await store.exercise(id: ids.single);
                        if (mounted) setState(() => _movement = picked);
                      });
                    }),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _movementBox(BuildContext context, Exercise e) {
    final c = context.colors;
    final selected = e.id == _movement?.id;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Borrow ${e.name}',
      excludeSemantics: true,
      onTap: () => setState(() => _movement = selected ? null : e),
      child: InkWell(
        onTap: () => setState(() => _movement = selected ? null : e),
        child: Container(
          height: 112,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: selected ? c.ink : c.line, width: selected ? 2 : 1),
          ),
          child: Center(child: SizedBox(width: 88, height: 80, child: ExerciseImage(pictureId(e)))),
        ),
      ),
    );
  }
}

/// A label over a group of choices.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleSmall),
  );
}
