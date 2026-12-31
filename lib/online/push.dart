/// Messages through Google: when somebody asks, answers, changes or cancels a planned workout, or a
/// trainer changes the plan. A message holds only its kind; Android makes the words (PushWords.kt).
/// Nothing is registered until someone signed in and 18 or older has said yes.
library;

import 'dart:async';

import 'package:fit_app/meet/meet.dart';
import 'package:fit_app/online/api.dart';
import 'package:fit_app/online/online.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/workout/live_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Null in a build without the Firebase settings: then nothing of it is shown or asked.
Push? push;

const _channel = MethodChannel('push');

/// The two switches, and the kinds of message each stands for.
enum FromOthers {
  meets(['asked', 'answered', 'changed', 'cancelled', 'started']),
  trainer(['trainer']);

  const FromOthers(this.kinds);
  final List<String> kinds;
}

const _kept = 'push', _address = 'pushAddress';

/// The part that only Android can do.
abstract interface class PushPhone {
  /// Registers with Google for [account] and gives the address to send to, or null if it cannot now.
  Future<String?> on(String account);

  /// Takes the registration back and shows no more.
  Future<void> off();

  /// What the service last gave, so that the next message can be told from it.
  Future<void> known(String account, String inbox);
}

class _Phone implements PushPhone {
  @override
  Future<String?> on(String account) => _channel.invokeMethod<String>('on', {'account': account});

  @override
  Future<void> off() => _channel.invokeMethod<void>('off');

  @override
  Future<void> known(String account, String inbox) =>
      _channel.invokeMethod<void>('known', {'account': account, 'inbox': inbox});
}

/// The messages of this build, or null. [onMessage] is called when one arrives while the app runs.
Future<Push?> configuredPush(Online online, {required void Function() onMessage}) async {
  try {
    if (await _channel.invokeMethod<bool>('available') != true) return null;
  } on MissingPluginException {
    return null;
  }
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'message') onMessage();
  });
  return Push(online, _Phone());
}

class Push extends ChangeNotifier {
  Push(this.online, this.phone) {
    _of = online.accountId;
    online.addListener(_heard);
  }

  final Online online;
  final PushPhone phone;

  String? _of;

  /// What the service was last told, by which sign-in and on which day: once a day keeps an address.
  (Object, String, String, int)? _told;

  /// Signed out, by choice or because the service ended the sign-in: off, and nothing stays shown.
  void _heard() {
    final before = _of;
    _of = online.accountId;
    if (before != null && before != _of) unawaited(_off());
  }

  @override
  void dispose() {
    online.removeListener(_heard);
    super.dispose();
  }

  Map<String, dynamic>? get _chosen => online.kept[_kept] as Map<String, dynamic>?;

  /// Whether the question has been answered since signing in.
  bool get asked => _chosen != null;

  bool wants(FromOthers group) => _chosen?[group.name] == true;

  /// The answer to the question: all of them, or none.
  Future<void> answer(bool yes) async {
    final by = online.current;
    if (by == null) return;
    if (yes) await live.askToAlert();
    await online.keep(by, _kept, {for (final group in FromOthers.values) group.name: yes});
    notifyListeners();
    await sync();
  }

  Future<void> set(FromOthers group, bool on) async {
    final by = online.current;
    if (by == null) return;
    if (on) await live.askToAlert();
    await online.keep(by, _kept, {for (final g in FromOthers.values) g.name: g == group ? on : wants(g)});
    notifyListeners();
    await sync();
  }

  /// Tells the service where this phone is reached and for what: at each start, once a day and after a
  /// change. A failure is left for the next time.
  Future<void> sync() async {
    final by = online.current;
    if (by == null || !online.adult || !asked) return;
    final kinds = [
      for (final group in FromOthers.values)
        if (wants(group)) ...group.kinds,
    ];
    final had = online.kept[_address] as String?;
    try {
      if (kinds.isEmpty) {
        if (had == null) return;
        _told = null;
        await phone.off();
        await online.act(by, 'DELETE', '/v1/me/push/$had');
        await online.keep(by, _address, null);
      } else {
        if (!await live.mayAlert()) return;
        final address = await phone.on(by.accountId);
        if (address == null) return;
        final tell = (by, address, kinds.join(), live.now() ~/ Duration.millisecondsPerDay);
        if (tell == _told) return;
        await online.act(by, 'PUT', '/v1/me/push/$address', body: {'kinds': kinds});
        _told = tell;
        await online.keep(by, _address, address);
        // The first message is told apart by what is there now.
        if (address != had) await meets?.sync(force: true);
      }
    } on Problem catch (e) {
      debugPrint('messages: ${e.code}');
    } on PlatformException catch (e) {
      debugPrint('messages: ${e.code}');
    }
  }

  Future<void> _off() async {
    try {
      await phone.off();
    } on Object catch (e) {
      debugPrint('messages: could not turn off: $e');
    }
  }
}

/// Asks for the alerts where someone first has a use for them: with the reason first, where messages
/// are built in and the question not yet answered.
Future<void> askForAlerts(BuildContext context) async {
  final part = push;
  if (part != null && part.online.signedIn && part.online.adult && !part.asked) {
    final yes = await confirm(
      context,
      title: 'Get a message when something changes?',
      body: 'It comes through Google, with no names and nothing about your training.',
      action: 'Yes',
      cancel: 'Not now',
      takes: false,
    );
    await part.answer(yes);
    if (!yes) return;
  }
  await meets?.askToAlert();
}
