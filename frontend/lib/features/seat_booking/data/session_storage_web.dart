import 'dart:js_interop';

@JS('localStorage')
external _JSStorage? get _localStorage;

extension type _JSStorage(JSObject _) implements JSObject {
  external JSString? getItem(String key);
  external void setItem(String key, String value);
  external void removeItem(String key);
}

Future<String?> loadSessionData(String key) async {
  try {
    return _localStorage?.getItem(key)?.toDart;
  } catch (_) {
    return null;
  }
}

Future<void> saveSessionData(String key, String value) async {
  try {
    _localStorage?.setItem(key, value);
  } catch (_) {}
}

Future<void> clearSessionData(String key) async {
  try {
    _localStorage?.removeItem(key);
  } catch (_) {}
}
