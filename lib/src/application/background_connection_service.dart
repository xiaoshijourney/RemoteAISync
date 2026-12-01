import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class BackgroundConnectionService {
  BackgroundConnectionService._();

  static const _channel = MethodChannel(
    'com.remotaisync/background-connection',
  );
  static const _storage = FlutterSecureStorage();

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<bool> readEnabled() async {
    if (!isSupported) return false;
    try {
      return await _storage.read(key: 'remoteaisync.backgroundConnection') ==
          'true';
    } catch (_) {
      return false;
    }
  }

  static Future<void> setEnabled(bool enabled) async {
    if (!isSupported) return;
    await _channel.invokeMethod<void>(enabled ? 'start' : 'stop');
    await _storage.write(
      key: 'remoteaisync.backgroundConnection',
      value: enabled.toString(),
    );
  }

  static Future<void> restore() async {
    if (await readEnabled()) {
      await _channel.invokeMethod<void>('start');
    }
  }
}
