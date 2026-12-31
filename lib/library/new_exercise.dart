import 'dart:async';

import 'package:fit_app/app.dart';
import 'package:fit_app/library/exercise_picker.dart';
import 'package:fit_app/library/model_view.dart';
import 'package:fit_app/library/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/sheet.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';

/// What is written down, and an exercise it is so for.
const _kinds = {
  Kind.weightReps: ('Weight and times', '40 kg, 10 times'),
  Kind.bodyweightReps: ('Only times', 'Push up'),
  Kind.duration: ('Time', 'Plank'),
  Kind.bodyweightAdded: ('Extra weight and times', 'Pull up with a plate'),
  Kind.bodyweightAssisted: ('Help and times', 'Pull up on the machine that helps'),
  Kind.distanceDuration: ('Distance and time', 'Running'),
};

/// The muscles under the parts of the body. Neck comes last, under none.
const _muscles = {
  'Chest': ['Chest'],
  'Back': ['Lats', 'Upper Back', 'Lower Back', 'Traps'],
  'Legs': ['Quads', 'Glutes', 'Hamstrings', 'Calves', 'Adductors', 'Abductors', 'Hip Flexors', 'Tibialis'],
  'Shoulders': ['Front Delts', 'Side Delts', 'Rear Delts'],
  'Arms': ['Biceps', 'Triceps', 'Forearms'],
  'Core': ['Core', 'Obliques'],
  '': ['Neck'],
};

Set<String> _words(String name) => name.toLowerCase().split(RegExp('[^a-z0-9]+')).where((w) => w.length > 2).toSet();

class NewExercisePage extends StatefulWidget {
  const NewExercisePage({super.key, this.name = ''});

  /// Already typed, when one comes from a search that found nothing.
  final String name;

  @override
  State<NewExercisePage> createState() => _NewExercisePageState();
}

class _NewExercisePageState extends State<NewExercisePage> {
  late final _name = TextEditingController(text: widget.name);
  var _kind = Kind.weightReps;

  /// What the person chose. None is filled in for them: a wrong one would count unnoticed.
  String? _chosenMuscle;
  Exercise? _movement;
  var _catalogue = <Exercise>[];
  var _saving = false;

  /// Saved, or left on purpose: nothing is asked.
  var _done = false;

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

  /// The one chosen, or else that of the movement picked as looking like it.
  String? get _muscle => _chosenMuscle ?? (_movement == null ? null : mainMuscle(_movement!));

  /// Three movements for the muscle chosen, or before that three whose names share a word; those
  /// closest to the name first.
  List<Exercise> get _suggested {
    final wanted = _words(_name.text);
    int shared(Exercise e) => _words(e.name).intersection(wanted).length;
    final same =
        _catalogue.where((e) => _chosenMuscle == null ? shared(e) > 0 : mainMuscle(e) == _chosenMuscle).toList()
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
    if (_muscle == null) await _chooseMuscle();
    final muscle = _muscle;
    if (muscle == null || !mounted) {
      _saving = false;
      return;
    }
    final saved = await attempt(context, () async {
      await store.createExercise(
        new_: NewExercise(name: _name.text, kind: _kind, muscle: muscle, clipId: _movement?.clipId),
      );
    });
    _saving = false;
    if (!saved) return;
    dataChanged.value++;
    if (!mounted) return;
    setState(() => _done = true);
    Navigator.pop(context);
  }

  Future<void> _leave() async {
    final yes = await confirm(context, title: 'Leave without saving?', action: 'Leave', cancel: 'Go on with it');
    if (!yes || !mounted) return;
    setState(() => _done = true);
    Navigator.pop(context);
  }

  Future<void> _chooseKind() async {
    final kind = await chooseOption(
      context,
      title: 'What do you write down?',
      current: _kind,
      options: [for (final MapEntry(:key, value: (label, example)) in _kinds.entries) (key, null, label, example)],
    );
    if (kind != null && mounted) setState(() => _kind = kind);
  }

  Future<void> _chooseMuscle() async {
    final muscle = await openSheet<String>(
      context,
      (context) => SheetPage('It works', [
        for (final MapEntry(key: group, value: muscles) in _muscles.entries) ...[
          if (group.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
              child: Semantics(
                header: true,
                child: Text(group, style: AppType.weight(600, 14).copyWith(color: context.colors.dim)),
              ),
            ),
          for (final muscle in muscles)
            SheetOption(
              null,
              capitalised(plainMuscle(muscle)),
              () => Navigator.pop(context, muscle),
              selected: muscle == _muscle,
            ),
        ],
      ]),
    );
    if (muscle != null && mounted) setState(() => _chosenMuscle = muscle);
  }

  Future<void> _lookForAnother() async {
    final ids = await pickExercises(context, single: true);
    if (ids.isEmpty || !mounted) return;
    await attempt(context, () async {
      final picked = await store.exercise(id: ids.single);
      if (mounted) setState(() => _movement = picked);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final empty = _name.text.trim().isEmpty;
    const line = UnderlineInputBorder(borderSide: BorderSide(width: 1));
    Widget left(Widget child) => Align(
      alignment: Alignment.centerLeft,
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child),
    );
    return PopScope(
      canPop: _done || empty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageHead(),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    const PageTitle('New exercise'),
                    left(
                      ExcludeSemantics(
                        child: Text('Name', style: AppType.small.copyWith(color: c.dim)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                      child: Semantics(
                        label: 'Name',
                        child: TextField(
                          controller: _name,
                          autofocus: true,
                          style: AppType.weight(650, 22),
                          textCapitalization: TextCapitalization.sentences,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            filled: false,
                            contentPadding: const EdgeInsets.symmetric(vertical: 8),
                            enabledBorder: line.copyWith(borderSide: BorderSide(color: c.ink)),
                          ),
                        ),
                      ),
                    ),
                    ValueRow('You write down', value: _kinds[_kind]!.$1, onTap: _chooseKind),
                    ValueRow(
                      'It works',
                      value: _muscle == null ? 'Choose' : capitalised(plainMuscle(_muscle!)),
                      onTap: _chooseMuscle,
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 4,
                        children: [
                          Semantics(
                            header: true,
                            child: Text('Which one looks like it?', style: AppType.weight(600, 17)),
                          ),
                          Text(
                            'Then you see that movement. You can leave it out.',
                            style: AppType.small.copyWith(color: c.dim),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        spacing: 4,
                        children: [for (final e in _suggested) Expanded(child: _still(context, e))],
                      ),
                    ),
                    left(QuietAction(_suggested.isEmpty ? 'Look for one' : 'Look for another', _lookForAnother)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: BigButton('Save', empty ? null : _save),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _still(BuildContext context, Exercise e) {
    final c = context.colors;
    final selected = e.id == _movement?.id;
    void tap() => setState(() => _movement = selected ? null : e);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Borrow ${e.name}',
      excludeSemantics: true,
      onTap: tap,
      child: InkWell(
        onTap: tap,
        child: Container(
          height: 104,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: c.up,
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: selected ? c.ink : Colors.transparent, width: 2),
          ),
          child: ExerciseImage(pictureId(e)),
        ),
      ),
    );
  }
}
