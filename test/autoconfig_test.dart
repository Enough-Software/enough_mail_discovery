import 'dart:io';

import 'package:enough_mail_discovery/enough_mail_discovery.dart';
import 'package:enough_mail_discovery/src/discover_helper.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

const _xml = '''<?xml version="1.0"?>
<clientConfig version="1.1">
  <emailProvider id="example.com">
    <domain>example.com</domain>
    <displayName>Mail at %EMAILDOMAIN%</displayName>
    <incomingServer type="imap">
      <hostname>imap.example.com</hostname>
      <port>143</port>
      <socketType>STARTTLS</socketType>
    </incomingServer>
    <outgoingServer type="smtp">
      <hostname>smtp.example.com</hostname>
      <port>587</port>
      <socketType>STARTTLS</socketType>
    </outgoingServer>
  </emailProvider>
</clientConfig>''';

void main() {
  test('encodes the address and parses secure autoconfig', () async {
    const email = 'a+b&c@example.com';
    final config = await http.runWithClient(
      () => Discover.discover(email, forceSslConnection: true),
      () => MockClient((request) async {
        expect(request.url.scheme, 'https');
        expect(request.url.queryParameters, {'emailaddress': email});
        return http.Response(_xml, 200);
      }),
    );
    expect(config?.displayName, 'Mail at example.com');
    expect(config?.preferredIncomingServer?.hostname, 'imap.example.com');
    expect(config?.preferredIncomingServer?.port, 993);
    expect(config?.preferredOutgoingServer?.port, 465);
    expect(config?.isFromInsecureSource, isFalse);
  });

  test('rejects HTML and flags a config from the HTTP fallback', () async {
    final requested = <String>[];
    final config = await http.runWithClient(
      () => Discover.discover('a@example.com', forceSslConnection: true),
      () => MockClient((request) async {
        requested.add(request.url.scheme);
        final body = request.url.scheme == 'https'
            ? '<!DOCTYPE html><html></html>'
            : _xml;
        return http.Response(body, 200);
      }),
    );
    expect(requested, ['https', 'http']);
    expect(config?.isFromInsecureSource, isTrue);
    expect(config?.preferredIncomingServer?.isSecureSocket, isTrue);
  });

  test('treats a TLS verification failure as a failed lookup', () async {
    final client = _FailingDiscoveryClient();
    final config = await HttpOverrides.runZoned(
      () => DiscoverHelper.discoverFromAutoConfigSubdomain('user@example.test'),
      createHttpClient: (_) => client,
    );
    expect(config, isNull);
    expect(client.requested.map((uri) => uri.scheme), ['https', 'http']);
  });

  test('extracts an MX domain with or without a trailing dot', () async {
    for (final suffix in ['', '.']) {
      final domain = await http.runWithClient(
        () => DiscoverHelper.discoverMxDomain('example.com'),
        () => MockClient((request) async {
          expect(request.url.queryParameters['type'], '15');
          return http.Response('''{"Answer":[{
            "name":"example.com.", "type":15, "TTL":60,
            "data":"10 mx.example.net$suffix"
          }]}''', 200);
        }),
      );
      expect(domain, 'example.net');
    }
  });

  test(
    'continues to the ISP database when the MX response is malformed',
    () async {
      final config = await http.runWithClient(
        () => Discover.discover('a@example.com', isWeb: true),
        () => MockClient(
          (request) async => switch (request.url.host) {
            'dns.google.com' => http.Response('{"Answer":false}', 200),
            'autoconfig.thunderbird.net' => http.Response(_xml, 200),
            _ => http.Response('', 404),
          },
        ),
      );
      expect(config?.preferredOutgoingServer?.hostname, 'smtp.example.com');
    },
  );
}

class _FailingDiscoveryClient implements HttpClient {
  final requested = <Uri>[];

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    requested.add(url);
    if (url.scheme == 'https') {
      throw const HandshakeException('CERTIFICATE_VERIFY_FAILED');
    }
    throw const SocketException('No HTTP endpoint');
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
