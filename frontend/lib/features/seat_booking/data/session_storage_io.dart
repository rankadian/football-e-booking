import 'dart:io';

final Map<String, String> _testMemoryStore = {};

bool get _isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

File _fileForKey(String key) {
  final safeName = key.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
  final dir = Directory(
    '${Directory.systemTemp.path}${Platform.pathSeparator}stadium_seat_3d_sessions',
  );
  return File('${dir.path}${Platform.pathSeparator}$safeName.json');
}

Future<String?> loadSessionData(String key) async {
  if (_isFlutterTest) {
    return _testMemoryStore[key];
  }
  try {
    final file = _fileForKey(key);
    if (!await file.exists()) return null;
    return await file.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> saveSessionData(String key, String value) async {
  if (_isFlutterTest) {
    _testMemoryStore[key] = value;
    return;
  }
  try {
    final file = _fileForKey(key);
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsString(value, flush: true);
  } catch (_) {}
}

Future<void> clearSessionData(String key) async {
  if (_isFlutterTest) {
    _testMemoryStore.remove(key);
    return;
  }
  try {
    final file = _fileForKey(key);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (_) {}
}
