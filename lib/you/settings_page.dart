import 'dart:async';
import 'dart:io';

import 'package:fit_app/coach/entries.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/online/profile_page.dart';
import 'package:fit_app/online/rules.dart';
import 'package:fit_app/online/see_page.dart';
import 'package:fit_app/online/shown.dart';
import 'package:fit_app/app.dart';
import 'package:fit_app/progress/backup_page.dart';
import 'package:fit_app/you/alerts_page.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/progress/underlined.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:fit_app/src/rust/api/store.dart' as api;
import 'package:fit_app/workout/plates.dart';
import 'package:fit_app/you/licences_page.dart';
import 'package:fit_app/you/privacy_page.dart';
import 'package:fit_app/you/training_alert.dart';
import 'package:material_ui/material_ui.dart';

/// The version in pubspec.yaml. A test keeps the two the same.
const appVersion = '1.1.0';

const _rests = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late var _downloaded = _size();
  var _alerts = false;

  /// Whether Android lets the app post, for the training days.
  var _allowed = false;

  /// They can be turned off in the phone's settings while this page waits.
  late final _lifecycle = AppLifecycleListener(onResume: _readAlerts);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _readAlerts();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readAlerts() async {
    try {
      final on = await live.alertsOn();
      final allowed = await live.mayAlert();
      if (mounted) {
        setState(() {
          _alerts = on;
          _allowed = allowed;
        });
      }
    } catch (error) {
      debugPrint('$error');
      if (mounted) showNote(ScaffoldMessenger.of(context), 'Could not see whether alerts are on.');
    }
  }

  Future<void> _setAlerts(bool on) async {
    final allowed = await live.setAlerts(on);
    if (!mounted) return;
    setState(() => _alerts = allowed);
    if (allowed) setState(() => _allowed = true);
    if (on && !allowed) showError(context, "Allow notifications for Brawno in the phone's settings first.");
  }

  Future<void> _setTraining(bool on) async {
    var done = true;
    if (!await attempt(context, () async => done = await setTrainingAlert(on)) || !mounted) return;
    if (done && on) setState(() => _allowed = true);
    if (!done) showError(context, "Allow notifications for Brawno in the phone's settings first.");
  }

  /// Bytes in the download folder. It holds a few hundred files at most.
  static int _size() {
    if (!clips.folder.existsSync()) return 0;
    return clips.folder.listSync(recursive: true).whereType<File>().fold(0, (total, file) => total + file.lengthSync());
  }

  Future<void> _change(core.Settings changed) async {
    try {
      await changeSettings(changed);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  /// A sheet with the choices of one setting, the one in use marked.
  Future<void> _choose<T>(String title, Map<T, String> options, T now, core.Settings Function(T) changed) async {
    final chosen = await choose(context, title, [for (final o in options.entries) (o.value, o.key)], current: now);
    if (chosen != null) await _change(changed(chosen));
  }

  Future<void> _delete() async {
    final yes = await confirm(
      context,
      title: 'Delete saved movements?',
      body: 'They load again with internet.',
      action: 'Delete',
      cancel: 'Keep them',
    );
    if (!yes) return;
    try {
      await clips.clear();
    } catch (error) {
      if (mounted) showError(context, error);
    }
    if (mounted) setState(() => _downloaded = _size());
  }

  void _open(Widget page) => unawaited(Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page)));

  /// How many of the three graphs anyone sees; null where this phone does not know.
  String? _seen(Shown? shown) {
    if (shown == null) return null;
    final seen = Graph.values.where((g) => shown.of(g) != Audience.nobody).length;
    return seen == 0 ? 'Nothing' : plural(seen, 'thing');
  }

  @override
  Widget build(BuildContext context) {
    final dim = context.colors.dim;
    final megabytes = _downloaded / 1000000;

    Widget setting<T>(String name, String title, Map<T, String> options, T now, core.Settings Function(T) changed) =>
        ValueRow(name, value: options[now], onTap: () => _choose(title, options, now, changed));

    return SubPage(
      top: const PageHead(),
      child: ValueListenableBuilder(
        valueListenable: settings,
        // Not a lazy list: it is short, and every setting is there for a screen reader.
        builder: (context, now, _) => SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const PageTitle('Settings'),
              // First: losing a phone is the one thing that cannot be undone.
              const SectionTitle('Backup'),
              const BackupRows(),
              const SectionTitle('Workouts'),
              setting(
                'Rest between sets',
                'Rest between sets',
                {for (final seconds in _rests) seconds: restText(seconds)},
                now.restS,
                (v) => now.change(restS: v),
              ),
              SwitchRow(
                'Screen stays on while I train',
                value: now.keepAwake,
                onChanged: (v) => _change(now.change(keepAwake: v)),
              ),
              setting(
                'Weights in',
                'Weights in',
                const {false: 'kg', true: 'lb'},
                now.pounds,
                (v) => now.change(pounds: v),
              ),
              setting(
                'The empty bar',
                'The empty bar weighs',
                barChoices(now.pounds),
                api.barWeight(settings: now),
                (v) => now.change(barGrams: v),
              ),
              setting(
                'Distances in',
                'Distances in',
                const {false: 'km', true: 'miles'},
                now.miles,
                (v) => now.change(miles: v),
              ),
              setting(
                'Figure',
                'Figure',
                const {false: 'Man', true: 'Woman'},
                now.femaleBody,
                (v) => now.change(femaleBody: v),
              ),
              const SectionTitle('Alerts'),
              SwitchRow('Tell me when rest is over', value: _alerts, onChanged: _setAlerts),
              SwitchRow(
                'Tell me on training days',
                value: now.trainingAlert == true && _allowed,
                onChanged: _setTraining,
              ),
              // Signed in, what comes from other people has a page of its own.
              if (online case final part?)
                ListenableBuilder(
                  listenable: part,
                  builder: (context, _) => part.signedIn
                      ? ValueRow(
                          'What your phone tells you',
                          forward: true,
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const AlertsPage()));
                            await _readAlerts();
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              const SectionTitle('Look'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: UnderWords(
                  const {core.Theme.system: 'As the phone', core.Theme.light: 'Light', core.Theme.dark: 'Dark'},
                  now.theme,
                  (v) => _change(now.change(theme: v)),
                ),
              ),
              if (online case final part?)
                ListenableBuilder(
                  listenable: part,
                  builder: (context, _) => !part.signedIn
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionTitle('Account'),
                            ValueRow(
                              'Your account',
                              under: 'Signed in with Google',
                              value: keptProfile(part)?.name,
                              forward: keptProfile(part) == null,
                              onTap: () => _open(const AccountPage()),
                            ),
                            if (part.adult)
                              ValueRow(
                                'What people see',
                                value: _seen(cachedShown(part)),
                                forward: cachedShown(part) == null,
                                onTap: () => _open(const SeePage()),
                              ),
                            if (part.adult) const CoachStart(),
                          ],
                        ),
                ),
              const SectionTitle('About'),
              ValueRow('Privacy', forward: true, onTap: () => _open(const PrivacyPage())),
              if (online != null) ValueRow('Rules', forward: true, onTap: () => openRules(context)),
              ValueRow('Licences', forward: true, onTap: () => _open(const LicencesPage())),
              ValueRow(
                'Saved movements',
                value: _downloaded == 0
                    ? 'None'
                    : '${megabytes < 0.1 ? 'Less than 0.1' : megabytes.toStringAsFixed(1)} MB',
                onTap: _downloaded == 0 ? null : _delete,
              ),
              const ValueRow('Version', value: appVersion),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                child: Text.rich(
                  TextSpan(
                    text: 'The plans and how-to texts are made with care. ',
                    children: [TextSpan(text: 'No coach has checked them.', style: AppType.weight(600, 15))],
                  ),
                  style: AppType.small.copyWith(color: dim),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
