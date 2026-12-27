import 'dart:io';

import 'package:enough_mail_discovery/enough_mail_discovery.dart';
import 'package:enough_mail_discovery/src/discover_helper.dart';
import 'package:test/test.dart';

void main() {
  test('returns a one-sided result and closes the probe socket', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final closed = server.first.then((socket) => socket.drain<void>());
    final result = await DiscoverHelper.probeConnections([
      DiscoverConnectionInfo(
        '127.0.0.1',
        server.port,
        ServerType.imap,
        isSecure: false,
      ),
    ]);
    expect(result.incoming?.port, server.port);
    expect(result.incoming?.socketType, SocketType.starttls);
    expect(result.outgoing, isNull);
    await closed.timeout(const Duration(seconds: 5));
  });

  test('probing with no hosts returns no settings', () async {
    final result = await Discover.probeHosts();
    expect(result.incoming, isNull);
    expect(result.outgoing, isNull);
  });
}
