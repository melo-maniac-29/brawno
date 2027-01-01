import 'dart:async';
import 'dart:math';

import 'package:fit_app/progress/backup.dart';
import 'package:fit_app/progress/drive.dart';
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

/// The later of two moments, either of which may not have been.
int? _later(int? a, int? b) => a == null || b == null ? a ?? b : max(a, b);

/// What the top of the page says of the Drive backup. "Not backed up since" only after three days of
/// trying: a day without a connection is nothing to worry about.
String _driveLine(DriveBackup drive) {
  final last = drive.lastMs, failing = drive.failingSinceMs;
  if (failing != null && drive.now().millisecondsSinceEpoch - failing >= const Duration(days: 3).inMilliseconds) {
    return 'Not backed up since ${relativeDay(dayOf(last ?? failing), drive.now(), inText: true)}.';
  }
  return last == null ? 'Not backed up yet.' : 'Backed up ${_when(last)}.';
}

/// Turned off, with this phone's backups left in Drive.
bool _keptInDrive(DriveBackup? drive) => drive != null && !drive.on && !drive.deleting && drive.lastMs != null;

bool _empty(BackupSummary s) => s.workouts + s.routines + s.weeks + s.exercises + s.bodyWeights == 0;

/// What the Drive row of Settings says: whether it is on, and where the workouts are.
String _driveState(DriveBackup drive, int? shared) {
  if (drive.on) {
    if (drive.needsPermission) return 'On. Brawno may no longer use your Google Drive.';
    final last = drive.lastMs;
    final line = _driveLine(drive);
    return last == null || line.startsWith('Not')
        ? 'On. $line'
        : 'On. Last backup: ${relativeDay(dayOf(last), drive.now(), inText: true)}';
  }
  if (_keptInDrive(drive)) return 'Off. Your backups stay in your Google Drive.';
  return shared == null
      ? 'Off. Your workouts are only on this phone.'
      : 'Off. Last backup file: ${relativeDay(dayOf(shared), DateTime.now(), inText: true)}.';
}

/// The backup rows of Settings. What can replace data is on [BackupPage], which asks first.
class BackupRows extends StatefulWidget {
  const BackupRows({super.key});

  @override
  State<BackupRows> createState() => _BackupRowsState();
}

class _BackupRowsState extends State<BackupRows> {
  int? _last;
  var _busy = false;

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
      // The rows work without it; the page itself says what is wrong.
    }
  }

  Future<void> _open() async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BackupPage()));
    await _look();
  }

  /// One thing at a time.
  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    _busy = true;
    await attempt(context, work);
    _busy = false;
    await _look();
  }

  Future<void> _make() => _do(() async {
    final messenger = ScaffoldMessenger.of(context);
    await shareBackup();
    // The app cannot know whether it arrived.
    showNote(messenger, 'Check that it arrived.');
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([driveBackup]),
    builder: (context, _) {
      final drive = driveBackup;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (drive != null)
            ValueRow(
              'Google Drive',
              under: _driveState(drive, _last),
              value: drive.on ? null : 'Turn on',
              forward: drive.on,
              onTap: drive.on ? _open : () => _do(drive.turnOn),
            )
          else
            ValueRow(
              'Last backup',
              under: _last == null ? 'Your workouts are only on this phone.' : null,
              value: _last == null ? 'Never' : capitalised(relativeDay(dayOf(_last!), DateTime.now(), inText: true)),
              onTap: _open,
            ),
          ValueRow('Make a backup file', forward: true, onTap: _make),
          ValueRow('A table of all sets', forward: true, onTap: () => _do(shareCsv)),
          ValueRow('Bring a backup back', forward: true, onTap: _open),
        ],
      );
    },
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

  /// Null where there is no Drive backup.
  final _drive = driveBackup;

  @override
  void initState() {
    super.initState();
    _look();
    // What is in Drive, and whether Google still lets the app in. Asks nothing.
    unawaited(_drive?.look().catchError((Object _) {}));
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
    if (live.workout != null) throw StateError('Finish your workout first.');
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
      title: nothingHere ? 'Restore this?' : 'Replace everything?',
      body: nothingHere
          ? inFile
          : '$inFile\n\n**On this phone now:** ${_holds(here)}. It will be replaced, your settings too.'
                '\n\nWe keep a copy first, so you can undo this.',
      action: nothingHere ? 'Restore' : 'Replace everything',
      cancel: nothingHere ? 'Not now' : 'Keep what I have',
      takes: !nothingHere,
      grave: !nothingHere,
    );
    if (!yes || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await restoreBackup(json);
    // Back from here on, whatever happens while showing it.
    showNote(messenger, 'Restored: ${_holds(file)}');
    await reloadApp();
    if (widget.welcome) navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _backUp(DriveBackup drive) => _do(() async {
    await drive.backUpNow();
    // An empty app is not backed up, and a button that does nothing says why.
    if (mounted && drive.lastMs == null && drive.problem == null && !drive.needsPermission) {
      showNote(ScaffoldMessenger.of(context), 'There is nothing to back up yet.');
    }
  });

  Future<void> _switch(DriveBackup drive) => _do(() async {
    if (!drive.on) {
      await drive.turnOn();
      return;
    }
    final others = {
      for (final file in drive.found)
        if (!file.thisPhone) file.phone,
    };
    final delete = await chooseOption<bool>(
      context,
      title: 'Turn off the Drive backup?',
      options: [
        (false, null, 'Turn off and keep them', 'The backups stay in your Google Drive'),
        (
          true,
          null,
          'Turn off and delete them',
          'This deletes the backups of all your phones${others.isEmpty ? '' : ', ${others.join(' and ')} too'}',
        ),
      ],
    );
    if (delete != null) await drive.turnOff(delete: delete);
  });

  Future<void> _fromDrive(DriveBackup drive) => _do(() async {
    _refuseWhileRunning();
    final files = await drive.files();
    if (files == null || !mounted) return;
    if (files.isEmpty) {
      showNote(ScaffoldMessenger.of(context), 'There is no backup in your Google Drive.');
      return;
    }
    final file = await chooseOption<DriveFile>(
      context,
      title: 'Which one?',
      about: drive.listedEmail == null ? null : 'In ${drive.listedEmail}',
      options: [
        for (final file in files)
          (file, null, '${file.phone}, ${_when(file.madeMs)}', plural(file.workouts, 'workout')),
      ],
    );
    if (file != null && mounted) await _replaceWith(await drive.download(file));
  });

  /// The newest backup another phone left in Drive, if any.
  String? _otherPhone(DriveBackup drive) {
    for (final file in drive.found) {
      if (!file.thisPhone) return 'Also in your Drive: ${file.phone}, ${_when(file.madeMs)}.';
    }
    return null;
  }

  Future<void> _make() => _do(() async {
    await shareBackup();
    // The app cannot know whether it did.
    if (mounted) showNote(ScaffoldMessenger.of(context), 'Check that it arrived.');
  });

  @override
  Widget build(BuildContext context) {
    final last = _later(_last, _drive?.lastMs);
    final before = _before;
    // On a phone with nothing on it there is nothing to switch on yet.
    final drive = widget.welcome ? null : _drive;
    return ListenableBuilder(
      listenable: Listenable.merge([live, _drive]),
      builder: (context, _) {
        final running = live.workout != null;
        final on = drive?.on ?? false;
        final other = drive == null || !on ? null : _otherPhone(drive);
        final bringFile = ValueRow(
          'Restore a backup',
          under: running ? 'Finish your workout first' : 'From a file. It replaces what is on this phone',
          forward: true,
          pale: running,
          onTap: _busy || running ? null : _restore,
        );
        return SubPage(
          top: const PageHead(),
          foot: BigButton(
            widget.welcome ? 'Choose a file' : (on ? 'Back up now' : 'Make a backup'),
            _busy ? null : (widget.welcome ? _restore : (on ? () => _backUp(drive!) : _make)),
          ),
          // Not a lazy list: it is short, and a screen reader finds all of it.
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageTitle('Backup'),
                _Words(
                  widget.welcome
                      ? 'Bring your training back.'
                      : on
                      ? _driveLine(drive!)
                      : last == null
                      ? 'No backup yet.'
                      : 'The last one was on ${_day(last)}.',
                  style: AppType.say,
                ),
                if (widget.welcome)
                  const _Words(
                    'Choose the backup file you made with Brawno. You see what is in it before anything happens.',
                  )
                else ...[
                  _Words(
                    on
                        ? 'In your own Google Drive, in a place only Brawno can open. We never see it.'
                        : _keptInDrive(drive)
                        ? 'Your backups stay in your Google Drive, and no new ones are made there. Turn it on again, or '
                              'send a backup file somewhere else.'
                        : 'Your workouts are only on this phone. If you lose it, they are gone. A backup is one file '
                              'with all of them. Send it somewhere else, for example to yourself.',
                  ),
                  const SectionTitle('What a backup holds'),
                  const _Words('Your workouts, saved workouts, plans, your own exercises, body weight and settings.'),
                  const SectionTitle('On a new phone'),
                  _Words(
                    on
                        ? 'Get Brawno, say you used it before, and restore from the same Google account.'
                        : 'Get Brawno, say you used it before, and choose your backup file.',
                  ),
                  const SizedBox(height: 8),
                ],
                if (drive != null) ...[
                  if (on && drive.needsPermission) ...[
                    const _Words('Brawno may no longer use your Google Drive.'),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: BigButton('Allow again', _busy ? null : () => _do(drive.allow), kind: BigKind.second),
                    ),
                  ] else if (on && drive.problem != null)
                    _Words(drive.problem!),
                  if (drive.deleting)
                    _Words(
                      drive.needsPermission
                          ? 'Brawno may no longer use your Google Drive, so it cannot delete the backups there. '
                                'Delete them in Google Drive: Settings, Manage apps.'
                          : 'The backups in Google Drive are not all deleted yet. Brawno tries again.',
                    ),
                  if (drive.notice != null) _Words(drive.notice!),
                  if (other != null) _Words(other),
                  SwitchRow('Google Drive', under: 'After each workout', value: on, onChanged: (_) => _switch(drive)),
                  if (on)
                    ValueRow(
                      'Google account',
                      under: drive.email ?? 'Which account cannot be shown',
                      forward: true,
                      onTap: _busy ? null : () => _do(drive.turnOn),
                    ),
                ],
                if (_drive != null)
                  ValueRow(
                    'Restore from Google Drive',
                    under: running ? 'Finish your workout first' : 'From this phone or another',
                    forward: true,
                    pale: running,
                    onTap: _busy || running ? null : () => _fromDrive(_drive),
                  ),
                if (!widget.welcome) ...[
                  if (on) ...[
                    const SectionTitle('Without Google'),
                    ValueRow('Save a file', forward: true, onTap: _busy ? null : _make),
                  ],
                  const SectionTitle('Restore'),
                  const _Words('What is in the backup takes the place of what is on this phone. You see both first.'),
                  bringFile,
                  ValueRow(
                    'A table of all sets',
                    under: 'For a spreadsheet. It cannot be restored',
                    forward: true,
                    onTap: _busy ? null : () => _do(shareCsv),
                  ),
                  if (before != null)
                    ValueRow(
                      'Undo the last restore',
                      under: running
                          ? 'Finish your workout first'
                          : '${capitalised(_holds(before))}, from ${_when(before.madeMs)}',
                      forward: true,
                      pale: running,
                      onTap: _busy || running ? null : _putBack,
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A sentence of the page.
class _Words extends StatelessWidget {
  const _Words(this.text, {this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
    child: Text(text, style: style ?? AppType.text),
  );
}
