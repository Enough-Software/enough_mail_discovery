import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Fetches small discovery documents without following insecure redirects.
class HttpHelper {
  HttpHelper._();

  /// The maximum decoded response size, in bytes.
  static const int maxResponseSize = 1024 * 1024;

  /// Returns a UTF-8 response body, or `null` if the lookup fails.
  ///
  /// [timeout] covers the entire request, including redirects and the body.
  /// Browsers cannot expose redirects without following them, so they reject
  /// redirects rather than risk a downgrade.
  static Future<String?> get(
    Uri uri, {
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 20),
    int maxRedirects = 5,
  }) async {
    final client = http.Client();
    try {
      return await _get(client, uri, headers, maxRedirects).timeout(timeout);
    } on Exception {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<String?> _get(
    http.Client client,
    Uri initialUri,
    Map<String, String> headers,
    int maxRedirects,
  ) async {
    var uri = initialUri;
    for (var redirects = 0; ; redirects++) {
      final request = http.Request('GET', uri)..followRedirects = false;
      request.headers.addAll(headers);
      final response = await client.send(request);
      if (response.statusCode != 200) {
        final location = response.headers['location'];
        final isRedirect = switch (response.statusCode) {
          301 || 302 || 303 || 307 || 308 => true,
          _ => false,
        };
        await response.stream.listen(null).cancel();
        if (!isRedirect || location == null || redirects >= maxRedirects) {
          return null;
        }
        final next = uri.resolve(location);
        if ((next.scheme != 'https' && next.scheme != 'http') ||
            (uri.scheme == 'https' && next.scheme != 'https')) {
          return null;
        }
        uri = next;
        continue;
      }

      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.stream) {
        if (chunk.length > maxResponseSize - bytes.length) {
          return null;
        }
        bytes.add(chunk);
      }
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    }
  }
}
