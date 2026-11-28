import 'package:flutter/foundation.dart';

class BackendConfig {
  static const String _envApiBase = String.fromEnvironment('API_BASE_URL');
  static const String _envWsBase = String.fromEnvironment('WS_BASE_URL');

  static String get apiBaseUrl {
    if (_envApiBase.isNotEmpty) return _envApiBase;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:3000/api/v1';
    }
    return 'http://localhost:3000/api/v1';
  }

  static String get wsUrl {
    if (_envWsBase.isNotEmpty) return _envWsBase;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'ws://10.0.2.2:3000/ws';
    }
    return 'ws://localhost:3000/ws';
  }
}
