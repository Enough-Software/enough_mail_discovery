import 'package:enough_mail_discovery/enough_mail_discovery.dart';
import 'package:test/test.dart';

void main() {
  const imap = ServerConfig(
    type: ServerType.imap,
    hostname: 'imap.example.com',
    port: 143,
    socketType: SocketType.starttls,
    authentication: Authentication.passwordClearText,
    authenticationAlternative: Authentication.oauth2,
    usernameType: UsernameType.emailLocalPart,
  );

  test('server config uses the enough_mail JSON format', () {
    final json = <String, dynamic>{
      'type': 'imap',
      'hostname': 'imap.example.com',
      'port': 143,
      'socketType': 'starttls',
      'authentication': 'passwordClearText',
      'authenticationAlternative': 'oauth2',
      'usernameType': 'emailLocalPart',
    };
    expect(imap.toJson(), json);
    expect(ServerConfig.fromJson(json), imap);
    expect(imap.getUserName('jane.doe@example.com'), 'jane.doe');
  });

  test('enforceSecureSockets handles an empty provider list', () {
    final config = ClientConfig(emailProviders: [])..enforceSecureSockets();
    expect(config.preferredIncomingServer, isNull);
    expect(config.isValid, isFalse);
  });

  test('enforceSecureSockets updates all preferred servers', () {
    final provider = ConfigEmailProvider()
      ..addIncomingServer(imap)
      ..addIncomingServer(imap.copyWith(type: ServerType.pop, port: 110))
      ..addOutgoingServer(imap.copyWith(type: ServerType.smtp, port: 587));
    final config = ClientConfig(emailProviders: [provider])
      ..enforceSecureSockets();

    final preferred = [
      config.preferredIncomingServer,
      config.preferredIncomingImapServer,
      config.preferredIncomingPopServer,
      config.preferredOutgoingServer,
      config.preferredOutgoingSmtpServer,
    ];
    expect(preferred.map((server) => server?.port), [993, 993, 995, 465, 465]);
    expect(
      preferred.map((server) => server?.socketType),
      everyElement(SocketType.ssl),
    );
    expect(provider.incomingServers?.first, imap);
  });
}
