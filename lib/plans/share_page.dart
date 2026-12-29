import 'package:fit_app/library/wording.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/publish_page.dart';
import 'package:fit_app/plans/wording.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/week/week.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The routines to share and the days of the week they are done on; empty for a single routine.
typedef _Data = ({String name, List<Routine> routines, List<int?> week, Map<String, Exercise> exercises});

/// Makes a plan file of one routine or a whole week and hands it to the share sheet.
class SharePage extends StatefulWidget {
  /// Of one routine with [routineId], or of the week with [weekId].
  const SharePage({super.key, this.routineId, this.weekId});
  final int? routineId;
  final int? weekId;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  final _title = TextEditingController();
  final _about = TextEditingController();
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
    final all = await loadRoutines();
    if (widget.weekId == null) {
      final routine = all.byId[widget.routineId];
      if (routine == null) throw StateError('That routine does not exist');
      return (name: routine.name, routines: [routine], week: const <int?>[], exercises: all.exercises);
    }
    final week = (await store.weeks()).firstWhere((w) => w.id == widget.weekId);
    final used = {for (final id in week.days) ?all.byId[id]}.toList();
    return (
      name: week.name,
      routines: used,
      week: [for (final id in week.days) all.byId[id] == null ? null : used.indexOf(all.byId[id]!)],
      exercises: all.exercises,
    );
  }

  Plan _plan(_Data data) {
    final days = data.week.nonNulls.length;
    return Plan(
      title: _title.text,
      about: _about.text,
      author: '',
      place: _place,
      days: days == 0 ? 1 : days,
      week: data.week,
      routines: data.routines,
    );
  }

  Future<void> _share(_Data data) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      final json = await store.writePlan(plan: _plan(data));
      await shareFile(fileName(_title.text), json);
    } on Object catch (e) {
      _failed = errorText(e);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    const back = PageTop(back: true);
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
    if (!_named && _title.text != data.name) _title.text = data.name;
    final moving = [for (final r in data.routines.take(4)) ?routinePicture(r, data.exercises)];
    return [
      Expanded(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Semantics(header: true, child: Text('Share ${data.name}', style: text.headlineLarge)),
            ),
            if (moving.isNotEmpty) ExcludeSemantics(child: ExerciseLine(moving, height: 128)),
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
        child: Column(
          children: [
            MainButton('Share plan file', _busy ? null : () => _share(data)),
            if (online != null)
              TextAction(
                'Publish for others to find',
                () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => PublishPage(
                      _plan(data),
                      week: widget.weekId != null,
                      localId: (widget.weekId ?? widget.routineId)!,
                    ),
                  ),
                ),
                center: true,
              ),
          ],
        ),
      ),
    ];
  }
}
