import 'package:fit_app/progress/backup.dart';
import 'package:fit_app/src/rust/api/store.dart' as store;
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' hide Theme;
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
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

/// "12 workouts, 3 routines and 2 body weights".
String _holds(BackupSummary s) {
  final parts = [
    if (s.workouts > 0) plural(s.workouts, 'workout'),
    if (s.routines > 0) plural(s.routines, 'routine'),
    if (s.weeks > 0) plural(s.weeks, 'week'),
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
  Widget build(BuildContext context) {
    final last = _last;
    return MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: 72,
        onTap: _open,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Backup'),
                  Text(
                    'Save, restore or export',
                    style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim),
                  ),
                ],
              ),
              if (last != null)
                Text(
                  capitalised(relativeDay(dayOf(last), DateTime.now(), inText: true)),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
            ],
          ),
        ),
      ),
    );
  }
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
    if (json != null) await _replaceWith(json, 'This file');
  });

  Future<void> _putBack() => _do(() async {
    _refuseWhileRunning();
    final json = await safetyCopy();
    if (json != null) await _replaceWith(json, 'The copy');
  });

  void _refuseWhileRunning() {
    if (live.workout != null) throw StateError('Finish or discard the running workout first.');
  }

  Future<void> _replaceWith(String json, String what) async {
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
    final replaced = _empty(here)
        ? ''
        : '\n\nOn this phone now: ${_holds(here)}. All of it is replaced, settings too. '
              'A copy is kept first, so you can put it back.';
    final yes = await confirm(
      context,
      title: _empty(here) ? 'Restore this backup?' : 'Replace everything on this phone?',
      body: '$what, made ${_when(file.madeMs)}, holds ${_holds(file)}.$dates$replaced',
      action: _empty(here) ? 'Restore' : 'Replace everything',
      cancel: _empty(here) ? 'Cancel' : 'Keep what I have',
    );
    if (!yes || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await restoreBackup(json);
    // Restored from here on, whatever happens while showing it.
    messenger.showSnackBar(SnackBar(content: Text('Restored ${_holds(file)}.')));
    await reloadApp();
    if (widget.welcome) navigator.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final dim = TextStyle(color: context.colors.dim);
    final last = _last;
    final before = _before;

    Widget row(String label, String under, VoidCallback onTap) => MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: 72,
        onTap: _busy ? null : onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            Text(under, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim)),
          ],
        ),
      ),
    );

    return SubPage(
      top: const PageTop(back: true, title: 'Backup'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListenableBuilder(
              listenable: live,
              builder: (context, _) => ListView(
                children: [
                  Say(
                    widget.welcome
                        ? 'Bring your training back.'
                        : last == null
                        ? 'No backup shared yet.'
                        : 'Backup shared ${_when(last)}.',
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                    child: Text(
                      widget.welcome
                          ? 'Choose a backup file you made with Brawno. You see what is in it before anything happens.'
                          : 'A backup is one file with your workouts, routines, weeks, exercises, body weight and settings. '
                                'Send it somewhere other than this phone, and check that it arrived.',
                      style: dim,
                    ),
                  ),
                  if (!widget.welcome) ...[
                    row(
                      'Restore from a file',
                      live.workout == null
                          ? 'Replaces what is on this phone'
                          : 'Finish or discard your running workout first',
                      _restore,
                    ),
                    row('Export workouts', 'A CSV file for spreadsheets. It cannot be restored.', () => _do(shareCsv)),
                    if (before != null)
                      row(
                        'Put back what was here before',
                        '${capitalised(_holds(before))}, saved ${_when(before.madeMs)}',
                        _putBack,
                      ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: widget.welcome
                ? MainButton('Choose a file', _busy ? null : _restore)
                : MainButton('Back up now', _busy ? null : () => _do(shareBackup)),
          ),
        ],
      ),
    );
  }
}
