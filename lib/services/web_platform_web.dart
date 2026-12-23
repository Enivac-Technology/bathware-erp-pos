import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'web_platform_types.dart';

@JS('window.localStorage')
external JSObject? get _localStorage;

@JS('fetch')
external JSPromise<_JsResponse> _jsFetch(JSString url, JSObject init);

extension type _JsResponse._(JSObject _) implements JSObject {
  external int get status;
  external JSPromise<JSString> text();
}

String? readWebLocalStorage(String key) {
  try {
    final storage = _localStorage;
    if (storage == null) return null;
    final val = storage.callMethod<JSAny?>('getItem'.toJS, key.toJS);
    return (val as JSString?)?.toDart;
  } catch (_) {
    return null;
  }
}

void writeWebLocalStorage(String key, String value) {
  try {
    final storage = _localStorage;
    if (storage == null) return;
    storage.callMethod<JSAny?>('setItem'.toJS, key.toJS, value.toJS);
  } catch (_) {
    // Ignore quota or private-browsing storage errors.
  }
}

Future<PlatformHttpResponse> sendPlatformHttpRequest({
  required String method,
  required Uri uri,
  Map<String, String> headers = const {},
  String? body,
  Duration connectTimeout = const Duration(seconds: 8),
  Duration timeout = const Duration(seconds: 15),
}) async {
  try {
    final init = JSObject();
    init.setProperty('method'.toJS, method.toJS);
    if (headers.isNotEmpty) {
      final jsHeaders = JSObject();
      headers.forEach((key, value) {
        jsHeaders.setProperty(key.toJS, value.toJS);
      });
      init.setProperty('headers'.toJS, jsHeaders);
    }
    if (body != null && method != 'GET') {
      init.setProperty('body'.toJS, body.toJS);
    }
    final response = await _jsFetch(uri.toString().toJS, init).toDart.timeout(
      timeout,
    );
    final raw = (await response.text().toDart.timeout(timeout)).toDart;
    return PlatformHttpResponse(statusCode: response.status, body: raw);
  } on TimeoutException {
    rethrow;
  } catch (e) {
    throw PlatformHttpNetworkException('$e');
  }
}
