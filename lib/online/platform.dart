/// The two things only the phone can do: Google sign-in and keeping the session secret.
library;

import 'package:flutter/services.dart';

/// Google sign-in.
abstract interface class Google {
  /// A token holding [nonce] for the account the person picks, or null if they close the picker.
  /// Throws a [PlatformException] when the phone cannot.
  Future<String?> idToken(String nonce);

  /// Forgets which account was picked.
  Future<void> forget();
}

/// Where the session is kept: encrypted with a key that never leaves the phone, and in no backup.
abstract interface class Vault {
  Future<String?> read();
  Future<void> write(String text);
  Future<void> delete();
}

const _channel = MethodChannel('online');

class PhoneGoogle implements Google {
  PhoneGoogle(this.clientId);
  final String clientId;

  @override
  Future<String?> idToken(String nonce) =>
      _channel.invokeMethod<String>('signIn', {'clientId': clientId, 'nonce': nonce});

  @override
  Future<void> forget() => _channel.invokeMethod<void>('forget');
}

class PhoneVault implements Vault {
  @override
  Future<String?> read() => _channel.invokeMethod<String>('read');

  @override
  Future<void> write(String text) => _channel.invokeMethod<void>('write', {'text': text});

  @override
  Future<void> delete() => _channel.invokeMethod<void>('delete');
}
