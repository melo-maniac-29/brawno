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
    Widget label(String words) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: Text(words, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            TopBar(left: TextAction('Cancel', () => Navigator.pop(context)), right: TextAction('Save', _save)),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                children: [
                  Text('New exercise', style: text.headlineLarge),
                  label('Name'),
                  Semantics(
                    label: 'Name',
                    child: TextField(
                      controller: _name,
                      textCapitalization: TextCapitalization.sentences,
                      onChanged: (_) => setState(() {}),
                      decoration: fieldDecoration(context),
                    ),
                  ),
                  label('What do you log?'),
                  _kindChoices(context),
                  label('Main muscle'),
                  OutlinedButton(
                    onPressed: () async {
                      final muscle = await choose(context, 'Main muscle', [
                        for (final m in _muscles) (m, m),
                      ], current: _muscle);
                      if (muscle != null) setState(() => _muscle = muscle);
                    },
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      alignment: Alignment.centerLeft,
                      backgroundColor: c.up,
                      side: BorderSide(color: c.line),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: Text(_muscle),
                  ),
                  label('Borrow a 3D movement'),
                  Text('Pick the closest one, or leave it empty.', style: text.bodySmall!.copyWith(color: c.dim)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final (i, e) in _suggested.indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(child: _movementBox(context, e)),
                      ],
                    ],
                  ),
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

  /// Two rows of three, or one column when the text is large.
  Widget _kindChoices(BuildContext context) {
    final c = context.colors;
    final columns = isBigText(context) ? 1 : 3;
    Widget choice((String, Kind) option) {
      final selected = option.$2 == _kind;
      return Semantics(
        button: true,
        selected: selected,
        child: InkWell(
          onTap: () => setState(() => _kind = option.$2),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.all(4),
            color: selected ? c.ink : null,
            alignment: Alignment.center,
            child: Text(
              option.$1,
              textAlign: TextAlign.center,
              style: TextStyle(color: selected ? c.bg : c.ink, fontWeight: selected ? FontWeight.w700 : null),
            ),
          ),
        ),
      );
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line),
      ),
      child: Column(
        children: [
          for (var row = 0; row < _kinds.length; row += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final option in _kinds.skip(row).take(columns)) Expanded(child: choice(option))],
              ),
            ),
        ],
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
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: selected ? c.ink : c.line, width: selected ? 2 : 1),
          ),
          child: Center(child: ExerciseImage(pictureId(e))),
        ),
      ),
    );
  }
}
