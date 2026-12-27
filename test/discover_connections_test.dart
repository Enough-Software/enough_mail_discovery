import 'dart:io';

import 'package:enough_mail_discovery/enough_mail_discovery.dart';
import 'package:enough_mail_discovery/src/discover_helper.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('closes the sockets used for probing', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final closed = server.first.then((socket) => socket.drain<void>());
    await DiscoverHelper.discoverFromConnections('example.com', [
      DiscoverConnectionInfo('127.0.0.1', server.port, ServerType.imap,
          isSecure: false),
    ]);
    await closed.timeout(const Duration(seconds: 5));
    await server.close();
  });
}
