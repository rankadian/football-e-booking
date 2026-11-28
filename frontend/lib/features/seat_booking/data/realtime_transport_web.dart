import 'dart:async';
import 'dart:js_interop';
import 'realtime_transport_types.dart';

@JS('fetch')
external JSPromise<_JSResponse> _jsFetch(String input, [JSAny? init]);

extension type _JSResponse(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<JSString> text();
}

@JS('WebSocket')
extension type _JSWebSocket._(JSObject _) implements JSObject {
  external factory _JSWebSocket(String url);
  external set onopen(JSFunction? value);
  external set onmessage(JSFunction? value);
  external set onerror(JSFunction? value);
  external set onclose(JSFunction? value);
  external void close();
}

extension type _JSMessageEvent(JSObject _) implements JSObject {
  external JSAny? get data;
}

Future<HttpResponseData> platformHttpRequest({
  required String method,
  required Uri uri,
  Map<String, String>? headers,
  String? body,
}) async {
  final initMap = <String, Object?>{
    'method': method,
    if (headers != null) 'headers': headers,
    if (body != null) 'body': body,
  };
  final response = await _jsFetch(
    uri.toString(),
    initMap.jsify(),
  ).toDart.timeout(const Duration(seconds: 5));
  final text = (await response.text().toDart.timeout(
    const Duration(seconds: 5),
  )).toDart;
  return HttpResponseData(statusCode: response.status, body: text);
}

Future<WsClientHandle> platformConnectWebSocket(
  Uri uri, {
  required void Function() onOpen,
  required void Function(String message) onMessage,
  required void Function(Object error) onError,
  required void Function() onDone,
}) {
  final completer = Completer<WsClientHandle>();
  final ws = _JSWebSocket(uri.toString());
  final handle = _WebWsHandle(ws);

  ws.onopen = ((JSAny? _) {
    onOpen();
    if (!completer.isCompleted) {
      completer.complete(handle);
    }
  }).toJS;

  ws.onmessage = ((_JSMessageEvent event) {
    final data = event.data;
    if (data != null && data.isA<JSString>()) {
      onMessage((data as JSString).toDart);
    }
  }).toJS;

  ws.onerror = ((JSAny? _) {
    const err = 'Koneksi WebSocket gagal.';
    if (!completer.isCompleted) {
      completer.completeError(StateError(err));
    } else {
      onError(StateError(err));
    }
  }).toJS;

  ws.onclose = ((JSAny? _) {
    if (!completer.isCompleted) {
      completer.completeError(
        StateError('Koneksi WebSocket ditutup sebelum terbuka.'),
      );
    } else {
      onDone();
    }
  }).toJS;

  return completer.future.timeout(
    const Duration(seconds: 4),
    onTimeout: () {
      handle.close();
      throw TimeoutException('Timeout menghubungkan WebSocket.');
    },
  );
}

class _WebWsHandle implements WsClientHandle {
  final _JSWebSocket _ws;
  bool _closed = false;

  _WebWsHandle(this._ws);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _ws.onopen = null;
    _ws.onmessage = null;
    _ws.onerror = null;
    _ws.onclose = null;
    try {
      _ws.close();
    } catch (_) {}
  }
}
