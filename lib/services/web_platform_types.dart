class PlatformHttpResponse {
  final int statusCode;
  final String body;

  const PlatformHttpResponse({
    required this.statusCode,
    required this.body,
  });
}

class PlatformHttpNetworkException implements Exception {
  final String message;

  const PlatformHttpNetworkException(this.message);

  @override
  String toString() => message;
}
