import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'web_platform_types.dart';

String? readWebLocalStorage(String key) => null;

void writeWebLocalStorage(String key, String value) {}

Future<PlatformHttpResponse> sendPlatformHttpRequest({
  required String method,
  required Uri uri,
  Map<String, String> headers = const {},
  String? body,
  Duration connectTimeout = const Duration(seconds: 8),
  Duration timeout = const Duration(seconds: 15),
}) async {
  final client = HttpClient()..connectionTimeout = connectTimeout;
  try {
    return await (() async {
      final request = await client.openUrl(method, uri);
      headers.forEach((key, value) {
        request.headers.set(key, value);
      });
      if (body != null && method != 'GET') {
        final bytes = utf8.encode(body);
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close();
      final raw = await response.transform(utf8.decoder).join();
      return PlatformHttpResponse(statusCode: response.statusCode, body: raw);
    })().timeout(timeout);
  } on SocketException catch (e) {
    throw PlatformHttpNetworkException(e.message);
  } on HandshakeException catch (e) {
    throw PlatformHttpNetworkException(e.message);
  } on HttpException catch (e) {
    throw PlatformHttpNetworkException(e.message);
  } finally {
    client.close(force: true);
  }
}
