/// What only the phone can do for the Drive backup: ask Google for the one permission, and say
/// what it is connected to. Android answers in DrivePart.kt, which only a build with the online
/// part has.
library;

import 'package:flutter/services.dart';

abstract interface class DrivePhone {
  /// Whether this phone has Google's services.
  Future<bool> available();

  /// A short-lived token for the app's own folder in Drive, never to be kept. With [ask] Google may
  /// show its questions; without, null means it would have to. Null also when the person says no.
  /// Throws a [PlatformException] when the phone cannot.
  Future<String?> token({required bool ask});

  /// Forgets a token Drive no longer takes.
  Future<void> forgetToken(String token);

  /// Whether the connection is one that costs nothing by the amount, as Wi-Fi.
  Future<bool> unmetered();

  /// What the person calls this phone.
  Future<String> name();

  /// A folder Android never copies to another phone.
  Future<String> folder();
}

class AndroidDrivePhone implements DrivePhone {
  static const _channel = MethodChannel('drive');

  @override
  Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<String?> token({required bool ask}) => _channel.invokeMethod<String>('token', {'ask': ask});

  @override
  Future<void> forgetToken(String token) => _channel.invokeMethod<void>('forget', {'token': token});

  @override
  Future<bool> unmetered() async => await _channel.invokeMethod<bool>('unmetered') ?? false;

  @override
  Future<String> name() async => await _channel.invokeMethod<String>('name') ?? 'Phone';

  @override
  Future<String> folder() async => (await _channel.invokeMethod<String>('folder'))!;
}
