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

/// Opens the phone's page for adding a Google account.
Future<void> addGoogleAccount() => _channel.invokeMethod<void>('addAccount');

/// Hands a link to another app.
Future<void> shareText(String text) => _channel.invokeMethod<void>('shareText', {'text': text});

/// Opens an https address in the browser.
Future<void> openLink(String url) => _channel.invokeMethod<void>('open', {'url': url});

/// The plan of a shared link that opened the app, once, or null.
Future<String?> takeLink() => _channel.invokeMethod<String>('takeLink');

/// Calls [onLink] when such a link arrives while the app is running; null stops that.
void onLinkReceived(void Function()? onLink) => _channel.setMethodCallHandler(
  onLink == null
      ? null
      : (call) async {
          if (call.method == 'link') onLink();
        },
);
