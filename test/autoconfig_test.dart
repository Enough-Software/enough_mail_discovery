import 'package:enough_mail_discovery/enough_mail_discovery.dart';
import 'package:enough_mail_discovery/src/discover_helper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _xml = '''<?xml version="1.0"?>
<clientConfig version="1.1">
  <emailProvider id="example.com">
    <domain>example.com</domain>
    <incomingServer type="imap">
      <hostname>imap.example.com</hostname>
      <port>993</port>
      <socketType>SSL</socketType>
    </incomingServer>
    <outgoingServer type="smtp">
      <hostname>smtp.example.com</hostname>
      <port>465</port>
      <socketType>SSL</socketType>
    </outgoingServer>
  </emailProvider>
</clientConfig>''';

Future<ClientConfig?> _discover(String body) => http.runWithClient(
      () => DiscoverHelper.discoverFromAutoConfigSubdomain('a@example.com'),
      () => MockClient((_) async => http.Response(body, 200)),
    );

void main() {
  test('parses an autoconfig file that starts with an XML declaration',
      () async {
    final config = await _discover(_xml);
    expect(config?.preferredIncomingServer?.hostname, 'imap.example.com');
  });

  test('ignores an HTML page', () async {
    expect(await _discover('<!DOCTYPE html><html></html>'), isNull);
  });
}
