import 'package:fit_app/progress/backup.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:material_ui/material_ui.dart';

/// "today at 7:42", "on 3 December at 18:05".
String _when(int ms) {
  final day = relativeDay(dayOf(ms), DateTime.now(), inText: true);
  return '${day == 'today' || day == 'yesterday' ? day : 'on $day'} at ${timeOfDayText(ms)}';
}

String _day(int ms) {
  final day = dayOf(ms);
  return '${day.day} ${monthName(day, DateTime.now())}';
}

/// "12 workouts, 3 plans and 2 body weights". A routine is a saved workout, a week a plan.
String _holds(BackupSummary s) {
  final parts = [
    if (s.workouts > 0) plural(s.workouts, 'workout'),
    if (s.routines > 0) plural(s.routines, 'saved workout'),
    if (s.weeks > 0) plural(s.weeks, 'plan'),
    if (s.exercises > 0) plural(s.exercises, 'own exercise'),
    if (s.bodyWeights > 0) plural(s.bodyWeights, 'body weight'),
  ];
  if (parts.isEmpty) return 'nothing but settings';
  if (parts.length == 1) return parts.single;
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

bool _empty(BackupSummary s) => s.workouts + s.routines + s.weeks + s.exercises + s.bodyWeights == 0;

/// The row in Settings that leads here.
class BackupRow extends StatefulWidget {
  const BackupRow({super.key});

  @override
  State<BackupRow> createState() => _BackupRowState();
}

class _BackupRowState extends State<BackupRow> {
  int? _last;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    try {
      final last = await lastShared();
      if (mounted) setState(() => _last = last);
    } catch (_) {
      // The row works without it; the page itself says what is wrong.
    }
  }

  Future<void> _open() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BackupPage()));
    await _look();
  }

  @override
  Widget build(BuildContext context) => ValueRow(
    'Backup',
    under: 'Your workouts are only on this phone',
    value: _last == null ? 'Never' : capitalised(relativeDay(dayOf(_last!), DateTime.now(), inText: true)),
    onTap: _open,
  );
}

/// Back up, restore and export. With [welcome], for a phone with nothing on it yet: restore only.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.welcome = false});
  final bool welcome;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  int? _last;

  /// What the copy from before the last restore holds, if it is worth putting back.
  BackupSummary? _before;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _look();
  }

  Future<void> _look() async {
    if (widget.welcome) return;
    int? last;
    BackupSummary? before;
    try {
      last = await lastShared();
      final copy = await safetyCopy();
      if (copy != null) {
        final holds = await store.lookAtBackup(json: copy);
        if (!_empty(holds)) before = holds;
      }
    } catch (error) {
      if (mounted) showError(context, error);
    }
    if (mounted) {
      setState(() {
        _last = last;
        _before = before;
      });
    }
  }

  /// One thing at a time.
  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } catch (error) {
      if (mounted) showError(context, error);
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _look();
  }

  Future<void> _restore() => _do(() async {
    _refuseWhileRunning();
    final json = await pickFile(maxBytes: maxBackupBytes);
    if (json != null) await _replaceWith(json);
  });

  Future<void> _putBack() => _do(() async {
    _refuseWhileRunning();
    final json = await safetyCopy();
    if (json != null) await _replaceWith(json);
  });

  void _refuseWhileRunning() {
    if (live.workout != null) throw StateError('Finish the running workout first.');
  }

  Future<void> _replaceWith(String json) async {
    final file = await store.lookAtBackup(json: json);
    final here = await presentData();
    if (!mounted) return;
    final first = file.firstWorkoutMs == null ? '' : _day(file.firstWorkoutMs!);
    final last = file.lastWorkoutMs == null ? '' : _day(file.lastWorkoutMs!);
    final dates = first.isEmpty
        ? ''
        : first == last
        ? ' ${file.workouts == 1 ? 'The workout is' : 'The workouts are'} from $first.'
        : ' The workouts are from $first to $last.';
    final inFile = '**In the file**, from ${_day(file.madeMs)}: ${_holds(file)}.$dates';
    final nothingHere = _empty(here);
    final yes = await confirm(
      context,
      title: nothingHere ? 'Bring this back?' : 'Replace everything?',
      body: nothingHere
          ? inFile
          : '$inFile\n\n**On this phone now:** ${_holds(here)}. They go, your settings too.'
                '\n\nWe keep a copy first, so you can go back.',
      action: nothingHere ? 'Bring it back' : 'Replace everything',
      cancel: nothingHere ? 'Not now' : 'Keep what I have',
      takes: !nothingHere,
      grave: !nothingHere,
    );
    if (!yes || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await restoreBackup(json);
    // Back from here on, whatever happens while showing it.
    showNote(messenger, 'Back again: ${_holds(file)}');
    await reloadApp();
    if (widget.welcome) navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _make() => _do(() async {
    await shareBackup();
    // The app cannot know whether it did.
    if (mounted) showNote(ScaffoldMessenger.of(context), 'Check that it arrived.');
  });

  @override
  Widget build(BuildContext context) {
    final last = _last;
    final before = _before;
    return SubPage(
      top: const PageHead(),
      foot: BigButton(
        widget.welcome ? 'Choose a file' : 'Make a backup',
        _busy ? null : (widget.welcome ? _restore : _make),
      ),
      child: ListenableBuilder(
        listenable: live,
        builder: (context, _) {
          final running = live.workout != null;
          return ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: [
              const PageTitle('Backup'),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
                child: Text(
                  widget.welcome
                      ? 'Bring your training back.'
                      : last == null
                      ? 'None yet.'
                      : 'The last one was on ${_day(last)}.',
                  style: AppType.say,
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
                child: Text(
                  widget.welcome
                      ? 'Choose the backup file you made with Brawno. You see what is in it before anything happens.'
                      : 'Your workouts are only on this phone. A backup is one file with all of them. '
                            'Send it somewhere else, for example to yourself.',
                  style: AppType.text,
                ),
              ),
              if (!widget.welcome) ...[
                ValueRow(
                  'Bring a backup back',
                  under: running ? 'Finish the running workout first' : 'It replaces what is on this phone',
                  forward: true,
                  pale: running,
                  onTap: _busy || running ? null : _restore,
                ),
                ValueRow(
                  'A table of all sets',
                  under: 'For a spreadsheet. It cannot be brought back',
                  forward: true,
                  onTap: _busy ? null : () => _do(shareCsv),
                ),
                if (before != null)
                  ValueRow(
                    'Go back to before',
                    under: running
                        ? 'Finish the running workout first'
                        : '${capitalised(_holds(before))}, from ${_when(before.madeMs)}',
                    forward: true,
                    pale: running,
                    onTap: _busy || running ? null : _putBack,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}
