import 'package:fit_app/library/wording.dart';
import 'package:fit_app/plans/plans.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef _Data = ({List<Routine> routines, Map<String, Exercise> exercises});

/// Makes a plan file of one routine or several and hands it to the share sheet.
class SharePage extends StatefulWidget {
  const SharePage({super.key, this.routineId});

  /// Chosen at first. Without it, all are.
  final int? routineId;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final _title = TextEditingController();
  final _about = TextEditingController();

  /// Null until the person has chosen: then they follow the routines.
  Set<int>? _chosen;
  int? _days;
  var _place = Place.gym;
  var _named = false;
  var _busy = false;
  String? _failed;

  @override
  void dispose() {
    _title.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<_Data> _load() async {
    final routines = [
      for (final r in await store.routines())
        if (r.exercises.isNotEmpty) r,
    ];
    return (
      routines: routines,
      exercises: await exercisesById([
        for (final r in routines)
          for (final e in r.exercises) e.exerciseId,
      ]),
    );
  }

  List<Routine> _picked(_Data data) {
    final one = data.routines.where((r) => r.id == widget.routineId);
    final ids = _chosen ?? {for (final r in one.isEmpty ? data.routines : one) r.id};
    return [
      for (final r in data.routines)
        if (ids.contains(r.id)) r,
    ];
  }

  Future<void> _share(List<Routine> routines, int days, String title) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      final json = await store.writePlan(
        plan: Plan(
          title: title,
          about: _about.text,
          author: '',
          place: _place,
          days: days,
          week: const [],
          routines: routines,
        ),
      );
      await shareFile(fileName(title), json);
    } on Object catch (e) {
      _failed = errorText(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final back = TopBar(left: TextAction('Back', () => Navigator.pop(context)));
    return Scaffold(
      body: SafeArea(
        child: Loader(
          header: back,
          load: _load,
          builder: (context, data) => Column(children: [back, ..._form(context, data)]),
        ),
      ),
    );
  }

  List<Widget> _form(BuildContext context, _Data data) {
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    if (data.routines.isEmpty) {
      return const [Say('There is no routine to share yet. Make one first.')];
    }
    final picked = _picked(data);
    final days = _days ?? picked.length.clamp(1, 7);
    final only = picked.length == 1 ? picked.single.name : null;
    if (!_named) {
      final suggested = only ?? 'My routines';
      if (_title.text != suggested) _title.text = suggested;
    }
    final moving = [for (final id in movingExercises(picked)) pictureId(data.exercises[id]!)];
    return [
      Expanded(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Semantics(
                header: true,
                child: Text(only == null ? 'Share your routines' : 'Share $only', style: text.headlineLarge),
              ),
            ),
            if (moving.isNotEmpty) ExcludeSemantics(child: ExerciseLine(moving, height: 128)),
            if (data.routines.length > 1) ...[
              const SectionTitle('Which routines'),
              for (final r in data.routines)
                SwitchRow(
                  r.name,
                  value: picked.any((p) => p.id == r.id),
                  onChanged: (on) => setState(() {
                    final ids = {for (final p in picked) p.id};
                    on ? ids.add(r.id) : ids.remove(r.id);
                    _chosen = ids;
                  }),
                ),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Labelled(
                    'Title',
                    child: TextField(
                      controller: _title,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [LengthLimitingTextInputFormatter(80)],
                      onChanged: (_) => _named = true,
                    ),
                  ),
                  Labelled(
                    'Who is it for? (optional)',
                    child: TextField(
                      controller: _about,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [LengthLimitingTextInputFormatter(500)],
                      minLines: 2,
                      maxLines: 4,
                    ),
                  ),
                  Labelled(
                    'Days a week',
                    child: Segmented<int>(
                      {for (var d = 1; d <= 7; d++) d: '$d'},
                      days,
                      (d) => setState(() => _days = d),
                      columns: 4,
                    ),
                  ),
                  Labelled(
                    'Where is it done?',
                    child: Segmented<Place>(
                      {for (final p in Place.values) p: placeName(p)},
                      _place,
                      (p) => setState(() => _place = p),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Your weights and history are not shared.',
                      style: text.bodyMedium!.copyWith(color: c.dim),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      if (_failed != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
          child: Semantics(
            liveRegion: true,
            child: Text(_failed!, style: TextStyle(color: c.hotText)),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: MainButton('Share plan file', _busy || picked.isEmpty ? null : () => _share(picked, days, _title.text)),
      ),
    ];
  }
}
