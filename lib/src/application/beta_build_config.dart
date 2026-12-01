import 'package:flutter/foundation.dart';

const _betaBuild = bool.fromEnvironment('RAS_BETA_MODE');
const betaHostUrl = String.fromEnvironment('RAS_BETA_HOST_URL');
const betaAccessKey = String.fromEnvironment('RAS_BETA_ACCESS_KEY');

bool get isBetaClient =>
    _betaBuild || (kIsWeb && Uri.base.path.startsWith('/app/beta'));

bool get isBetaClientConfigured {
  final uri = Uri.tryParse(betaHostUrl);
  return uri != null &&
      uri.scheme == 'wss' &&
      uri.host.isNotEmpty &&
      (uri.path.isEmpty || uri.path == '/' || uri.path == '/ws') &&
      betaAccessKey.length >= 32;
}
