import 'dart:io';

import 'package:fit_app/app.dart';
import 'package:fit_app/src/rust/third_party/fit_core/model.dart' as core;
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/you/licences.dart';
import 'package:fit_app/you/parts.dart';
import 'package:material_ui/material_ui.dart';

/// The version in pubspec.yaml. A test keeps the two the same.
const appVersion = '1.0.0';

const _rests = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300];

String _restText(int seconds) => seconds == 0 ? 'Off' : formatClock(Duration(seconds: seconds));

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
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          const SectionTitle('Rest between sets'),
          for (final seconds in _rests)
            Semantics(
              selected: seconds == settings.value.restS,
              button: true,
              child: Ruled(
                minHeight: 52,
                onTap: () => Navigator.pop(context, seconds),
                child: Text(
                  _restText(seconds),
                  style: seconds == settings.value.restS ? const TextStyle(fontWeight: FontWeight.w700) : null,
                ),
              ),
            ),
        ],
      ),
    );
    if (chosen != null) await _change(restS: chosen);
  }

  Future<void> _clear() async {
    final yes = await confirm(
      context,
      title: 'Clear downloads?',
      body: 'The 3D files are downloaded again the next time they are needed.',
      yes: 'Clear',
      no: 'Keep them',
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
    final c = context.colors;
    final small = Theme.of(context).textTheme.bodySmall!.copyWith(color: c.dim);
    const strong = TextStyle(fontWeight: FontWeight.w700);
    final megabytes = _downloaded / 1000000;

    Widget row(String label, {String? under, String? value, VoidCallback? onTap}) {
      final ruled = Ruled(
        onTap: onTap,
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 14,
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
      );
      return onTap == null
          ? MergeSemantics(child: ruled)
          : MergeSemantics(child: Semantics(button: true, child: ruled));
    }

    return SubPage(
      top: TopBar(left: TextAction('Back', () => Navigator.pop(context)), title: 'Settings'),
      child: ValueListenableBuilder(
        valueListenable: settings,
        builder: (context, now, _) => ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const SectionTitle('Appearance'),
            _Choice(
              const {core.Theme.system: 'System', core.Theme.dark: 'Dark', core.Theme.light: 'Light'},
              now.theme,
              (v) => _change(theme: v),
            ),
            const SectionTitle('Weight'),
            _Choice(const {false: 'kg', true: 'lb'}, now.pounds, (v) => _change(pounds: v)),
            const SectionTitle('Distance'),
            _Choice(const {false: 'km', true: 'miles'}, now.miles, (v) => _change(miles: v)),
            const SectionTitle('Body in 3D'),
            _Choice(const {false: 'Male', true: 'Female'}, now.femaleBody, (v) => _change(femaleBody: v)),
            const SectionTitle('Training'),
            row('Rest between sets', value: _restText(now.restS), onTap: _chooseRest),
            DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: SwitchListTile(
                title: const Text('Keep screen on'),
                value: now.keepAwake,
                onChanged: (v) => _change(keepAwake: v),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                minTileHeight: 68,
              ),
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

/// Two or three options side by side, the chosen one filled.
class _Choice<T> extends StatelessWidget {
  const _Choice(this.options, this.chosen, this.onChoose);
  final Map<T, String> options;
  final T chosen;
  final ValueChanged<T> onChoose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            for (final MapEntry(:key, :value) in options.entries)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: key == chosen,
                  inMutuallyExclusiveGroup: true,
                  child: InkWell(
                    onTap: () => onChoose(key),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 48),
                      color: key == chosen ? c.ink : null,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      alignment: Alignment.center,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: key == chosen ? TextStyle(color: c.bg, fontWeight: FontWeight.w700) : null,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
