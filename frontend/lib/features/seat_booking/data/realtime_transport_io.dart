import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'realtime_transport_types.dart';

Future<HttpResponseData> platformHttpRequest({
  required String method,
  required Uri uri,
  Map<String, String>? headers,
  String? body,
}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client
        .openUrl(method, uri)
        .timeout(const Duration(seconds: 4));
    headers?.forEach((k, v) => request.headers.set(k, v));
    if (body != null) {
      final bytes = utf8.encode(body);
      request.contentLength = bytes.length;
      request.add(bytes);
    }
    final response = await request.close().timeout(const Duration(seconds: 5));
    final responseBody = await response
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 5));
    return HttpResponseData(
      statusCode: response.statusCode,
      body: responseBody,
    );
  } finally {
    client.close(force: true);
  }
}

Future<WsClientHandle> platformConnectWebSocket(
  Uri uri, {
  required void Function() onOpen,
  required void Function(String message) onMessage,
  required void Function(Object error) onError,
  required void Function() onDone,
}) async {
  final socket = await WebSocket.connect(
    uri.toString(),
  ).timeout(const Duration(seconds: 4));
  onOpen();
  final sub = socket.listen(
    (data) {
      if (data is String) {
        onMessage(data);
      }
    },
    onError: onError,
    onDone: onDone,
    cancelOnError: false,
  );
  return _IoWsHandle(socket, sub);
}

class _IoWsHandle implements WsClientHandle {
  final WebSocket _socket;
  final StreamSubscription<dynamic> _sub;
  bool _closed = false;

  _IoWsHandle(this._socket, this._sub);

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _sub.cancel();
    _socket.close();
  }
}
