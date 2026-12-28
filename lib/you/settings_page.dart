import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/licences.dart';
import 'package:material_ui/material_ui.dart';

/// The version in pubspec.yaml. A test keeps the two the same.
const appVersion = '1.0.0';

const _rests = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late var _downloaded = _size();

  /// Bytes in the download folder. It holds a few hundred files at most.
  static int _size() {
    if (!clips.folder.existsSync()) return 0;
    return clips.folder.listSync(recursive: true).whereType<File>().fold(0, (total, file) => total + file.lengthSync());
  }

  Future<void> _change({
    core.Theme? theme,
    bool? pounds,
    bool? miles,
    int? restS,
    bool? keepAwake,
    bool? femaleBody,
  }) async {
    final now = settings.value;
    try {
      await changeSettings(
        core.Settings(
          theme: theme ?? now.theme,
          pounds: pounds ?? now.pounds,
          miles: miles ?? now.miles,
          restS: restS ?? now.restS,
          keepAwake: keepAwake ?? now.keepAwake,
          femaleBody: femaleBody ?? now.femaleBody,
        ),
      );
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  Future<void> _chooseRest() async {
    final chosen = await choose(context, 'Rest between sets', [
      for (final seconds in _rests) (restText(seconds), seconds),
    ], current: settings.value.restS);
    if (chosen != null) await _change(restS: chosen);
  }

  Future<void> _clear() async {
    final yes = await confirm(
      context,
      title: 'Clear downloads?',
      body: 'The 3D files are downloaded again the next time they are needed.',
      action: 'Clear',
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

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: context.colors.dim);
    final strong = Theme.of(context).textTheme.titleSmall!;
    final megabytes = _downloaded / 1000000;

    Widget row(String label, {String? under, String? value, VoidCallback? onTap}) => MergeSemantics(
      child: Ruled(
        line: false,
        minHeight: 72,
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  if (under != null) Text(under, style: small),
                ],
              ),
              if (value != null) Text(value, style: strong),
            ],
          ),
        ),
      ),
    );

    Widget strip(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 24), child: child);

    return SubPage(
      top: TopBar(left: TextAction('Back', () => Navigator.pop(context)), title: 'Settings'),
      child: ValueListenableBuilder(
        valueListenable: settings,
        builder: (context, now, _) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const SectionTitle('Appearance'),
            strip(
              Segmented(
                const {core.Theme.system: 'System', core.Theme.dark: 'Dark', core.Theme.light: 'Light'},
                now.theme,
                (v) => _change(theme: v),
              ),
            ),
            const SectionTitle('Weight'),
            strip(Segmented(const {false: 'kg', true: 'lb'}, now.pounds, (v) => _change(pounds: v))),
            const SectionTitle('Distance'),
            strip(Segmented(const {false: 'km', true: 'miles'}, now.miles, (v) => _change(miles: v))),
            const SectionTitle('Body in 3D'),
            strip(Segmented(const {false: 'Male', true: 'Female'}, now.femaleBody, (v) => _change(femaleBody: v))),
            const SectionTitle('Training'),
            row('Rest between sets', value: restText(now.restS), onTap: _chooseRest),
            SwitchRow(
              'Keep screen on',
              value: now.keepAwake,
              onChanged: (v) => _change(keepAwake: v),
            ),
            const SectionTitle('Your data'),
            row(
              'Clear downloads',
              under: _downloaded == 0
                  ? 'Nothing downloaded'
                  : '${megabytes < 0.1 ? 'Less than 0.1' : megabytes.toStringAsFixed(1)} MB on this phone',
              onTap: _downloaded == 0 ? null : _clear,
            ),
            const SectionTitle('About'),
            row(
              'Licences',
              onTap: () {
                addLicences();
                showLicensePage(context: context, applicationName: 'Brawno', applicationVersion: appVersion);
              },
            ),
            row('Version', value: appVersion),
          ],
        ),
      ),
    );
  }
}
