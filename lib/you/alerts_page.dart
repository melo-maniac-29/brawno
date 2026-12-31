/// Settings, Alerts: what the phone may tell, one switch for each.
library;

import 'dart:async';

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/push.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/ui/widgets.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AlertsPage extends StatefulWidget {
  const AlertsPage({super.key});

  @override
  State<AlertsPage> createState() => _AlertsPageState();
}

class _AlertsPageState extends State<AlertsPage> {
  /// Whether Android lets the app post, and whether the rest alert is on.
  var _allowed = true;
  var _rest = false;

  /// They can be turned off in the phone's settings while this page waits.
  late final _lifecycle = AppLifecycleListener(onResume: _resumed);

  @override
  void initState() {
    super.initState();
    _lifecycle;
    _read();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _resumed() {
    _read();
    unawaited(push?.sync());
  }

  Future<void> _read() async {
    try {
      final allowed = await live.mayAlert();
      final rest = await live.alertsOn();
      if (mounted) {
        setState(() {
          _allowed = allowed;
          _rest = rest;
        });
      }
    } on Object catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Android asks a couple of times only; after that it is its own settings.
  Future<void> _turnOn() async {
    try {
      if (!await live.askToAlert()) await const MethodChannel('phone').invokeMethod<void>('alertSettings');
      await _read();
      await push?.sync();
    } on Object catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _setRest(bool on) async {
    final rest = await live.setAlerts(on);
    await _read();
    if (mounted && on && !rest) showError(context, "Allow notifications for Brawno in the phone's settings first.");
  }

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: ListenableBuilder(
      listenable: Listenable.merge([meets, push]),
      builder: (context, _) {
        final planned = meets;
        final others = push;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PageTitle('Alerts'),
            if (!_allowed)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Alerts are off for Brawno.', style: AppType.text),
                    TextAction('Turn on', _turnOn),
                  ],
                ),
              ),
            SwitchRow('Rest is over', value: _rest, onChanged: _setRest),
            if (planned != null && planned.online.signedIn && planned.online.adult)
              SwitchRow(
                'Before a workout with others',
                under: 'One hour before',
                value: planned.alertsOn && _allowed,
                onChanged: (on) async {
                  await planned.setAlerts(on);
                  if (on) await planned.askToAlert();
                  await _read();
                },
              ),
            if (others != null && others.online.signedIn && others.online.adult) ...[
              const SectionTitle('From other people'),
              for (final (group, name, under) in const [
                (FromOthers.meets, 'Invitations and answers', 'Also changes and cancelling'),
                (FromOthers.trainer, 'Changes by my trainer', null),
              ])
                SwitchRow(
                  name,
                  under: under,
                  value: others.wants(group) && _allowed,
                  onChanged: (on) async {
                    await others.set(group, on);
                    await _read();
                  },
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Text(
                  'The last two come through Google. They hold no names and nothing about your training, only that '
                  'there is something new.',
                  style: AppType.text.copyWith(color: context.colors.dim),
                ),
              ),
            ],
          ],
        );
      },
    ),
  );
}
