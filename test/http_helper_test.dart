import 'dart:async';
import 'dart:typed_data';

import 'package:enough_mail_discovery/src/http_helper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

final _uri = Uri.https('example.com', '/start');

void main() {
  test(
    'follows a relative HTTPS redirect without auto-following redirects',
    () async {
      final requested = <String>[];
      final body = await http.runWithClient(
        () => HttpHelper.get(_uri),
        () => MockClient((request) async {
          expect(request.followRedirects, isFalse);
          final path = request.url.path;
          requested.add(path);
          return path == '/start'
              ? http.Response('', 302, headers: {'location': '/next'})
              : http.Response('settings', 200);
        }),
      );
      expect(body, 'settings');
      expect(requested, ['/start', '/next']);
    },
  );

  test('rejects HTTPS-to-HTTP redirects', () async {
    final requested = <Uri>[];
    final body = await http.runWithClient(
      () => HttpHelper.get(_uri),
      () => MockClient((request) async {
        requested.add(request.url);
        return http.Response(
          '',
          302,
          headers: {'location': 'http://example.com/'},
        );
      }),
    );
    expect(body, isNull);
    expect(requested, [_uri]);
  });

  test('bounds the number of redirects', () async {
    var requests = 0;
    final body = await http.runWithClient(
      () => HttpHelper.get(_uri, maxRedirects: 2),
      () => MockClient((_) async {
        requests++;
        return http.Response('', 302, headers: {'location': '/start'});
      }),
    );
    expect(body, isNull);
    expect(requests, 3);
  });

  test('rejects a response that exceeds the size limit', () async {
    final body = await http.runWithClient(
      () => HttpHelper.get(_uri),
      () => MockClient.streaming(
        (_, _) async => http.StreamedResponse(
          Stream.fromIterable([
            Uint8List(HttpHelper.maxResponseSize),
            [0],
          ]),
          200,
        ),
      ),
    );
    expect(body, isNull);
  });

  test('times out while waiting for headers', () async {
    final client = _StallingClient(waitForHeaders: true);
    final body = await http.runWithClient(
      () => HttpHelper.get(_uri, timeout: const Duration(milliseconds: 50)),
      () => client,
    );
    expect(body, isNull);
    expect(client.isClosed, isTrue);
  });

  test('times out while reading the body', () async {
    final client = _StallingClient(waitForHeaders: false);
    final body = await http.runWithClient(
      () => HttpHelper.get(_uri, timeout: const Duration(milliseconds: 50)),
      () => client,
    );
    expect(body, isNull);
    expect(client.isClosed, isTrue);
  });
}

class _StallingClient extends http.BaseClient {
  _StallingClient({required this.waitForHeaders});

  final bool waitForHeaders;
  final _response = Completer<http.StreamedResponse>();
  final _stream = StreamController<List<int>>();
  bool isClosed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      waitForHeaders
      ? _response.future
      : http.StreamedResponse(_stream.stream, 200);

  @override
  void close() {
    isClosed = true;
    if (waitForHeaders) {
      _response.completeError(http.ClientException('Client closed'));
    } else {
      _stream.addError(http.ClientException('Client closed'));
    }
    unawaited(_stream.close());
  }
}
