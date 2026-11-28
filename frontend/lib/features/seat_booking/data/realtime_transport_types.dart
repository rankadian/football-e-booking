class HttpResponseData {
  final int statusCode;
  final String body;

  const HttpResponseData({required this.statusCode, required this.body});
}

abstract interface class WsClientHandle {
  void close();
}
