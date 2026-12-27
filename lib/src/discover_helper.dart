import 'dart:async';

import 'package:collection/collection.dart' show IterableExtension;
import 'package:universal_io/io.dart';
import 'package:xml/xml.dart' as xml;

import 'client_config.dart';
import 'dns/dns_utils.dart';
import 'dns/rrecord_type.dart';
import 'http_helper.dart';

/// Low-level helper methods for mail discovery.
class DiscoverHelper {
  /// Extracts the domain from the email address (the part after the @)
  static String getDomainFromEmail(String emailAddress) =>
      emailAddress.substring(emailAddress.lastIndexOf('@') + 1);

  /// Automatically discovers mail configuration from sub-domain
  ///
  /// compare: https://developer.mozilla.org/en-US/docs/Mozilla/Thunderbird/Autoconfiguration
  static Future<ClientConfig?> discoverFromAutoConfigSubdomain(
    String emailAddress, {
    String? domain,
    bool isLogEnabled = false,
  }) async {
    domain ??= getDomainFromEmail(emailAddress);
    final uri = Uri(
      scheme: 'https',
      host: 'autoconfig.$domain',
      path: '/mail/config-v1.1.xml',
      queryParameters: {'emailaddress': emailAddress},
    );
    final secure = await _fetchConfig(uri, isLogEnabled: isLogEnabled);
    if (secure != null) {
      return secure;
    }

    // A separate HTTP lookup is allowed, but its result must be flagged.
    return (await _fetchConfig(
      uri.replace(scheme: 'http'),
      isLogEnabled: isLogEnabled,
    ))?..isFromInsecureSource = true;
  }

  /// Looks up domain referenced by the domain's DNS MX record
  static Future<String?> discoverMxDomain(String domain) async {
    final mxRecords = await DnsUtils.lookupRecord(domain, RRecordType.MX);
    if (mxRecords == null || mxRecords.isEmpty) {
      return null;
    }
    // the record data is `<priority> <host>`, the host usually but not
    // always ends with a dot, e.g. `10 mx.example.com.`
    var mxHost = mxRecords.first.data.trim();
    if (mxHost.endsWith('.')) {
      mxHost = mxHost.substring(0, mxHost.length - 1);
    }
    mxHost = mxHost.split(RegExp(r'\s+')).last;
    // remove the host name, keep the domain:
    final dotIndex = mxHost.indexOf('.');
    if (dotIndex == -1 || dotIndex == mxHost.length - 1) {
      return null;
    }

    return mxHost.substring(dotIndex + 1);
  }

  /// Automatically discovers mail configuration from Mozilla ISP DB
  ///
  /// Compare: https://developer.mozilla.org/en-US/docs/Mozilla/Thunderbird/Autoconfiguration
  static Future<ClientConfig?> discoverFromIspDb(
    String domain, {
    bool isLogEnabled = false,
  }) => _fetchConfig(
    Uri.https('autoconfig.thunderbird.net', '/v1.1/$domain'),
    isLogEnabled: isLogEnabled,
  );

  static Future<ClientConfig?> _fetchConfig(
    Uri uri, {
    required bool isLogEnabled,
  }) async {
    if (isLogEnabled) {
      print('Discover: trying ${uri.origin}${uri.path}');
    }
    final text = await HttpHelper.get(uri);
    return text == null ? null : parseClientConfig(text);
  }

  /// Discovers settings from the list of [domains]
  static Future<ClientConfig?> discoverFromCommonDomains(
    List<String> domains, {
    bool isLogEnabled = false,
  }) async {
    assert(domains.isNotEmpty, 'At least 1 input domain is required');
    final baseDomain = domains.first;
    final variations = _generateDomainBasedVariations(baseDomain);
    for (var i = 1; i < domains.length; i++) {
      _generateDomainBasedVariations(domains[i], variations);
    }

    return discoverFromConnections(
      baseDomain,
      variations,
      isLogEnabled: isLogEnabled,
    );
  }

  /// Discovers the settings from the given [baseDomain]
  static Future<ClientConfig?> discoverFromConnections(
    String baseDomain,
    List<DiscoverConnectionInfo> connectionInfos, {
    bool isLogEnabled = false,
  }) async {
    final (:incoming, :outgoing) = await probeConnections(
      connectionInfos,
      isLogEnabled: isLogEnabled,
    );
    if (incoming == null || outgoing == null) {
      return null;
    }
    final provider =
        ConfigEmailProvider(
            id: baseDomain,
            domains: [baseDomain],
            displayName: baseDomain,
            displayShortName: baseDomain,
          )
          ..addIncomingServer(incoming)
          ..addOutgoingServer(outgoing);
    return ClientConfig(version: '1', emailProviders: [provider]);
  }

  /// Probes common ports for the specified hosts independently.
  static Future<({ServerConfig? incoming, ServerConfig? outgoing})> probeHosts({
    String? incomingHost,
    String? outgoingHost,
    bool isLogEnabled = false,
  }) {
    final candidates = <DiscoverConnectionInfo>[];
    if (incomingHost != null) {
      addIncomingVariations(incomingHost, candidates);
    }
    if (outgoingHost != null) {
      addOutgoingVariations(outgoingHost, candidates);
    }
    return probeConnections(candidates, isLogEnabled: isLogEnabled);
  }

  /// Probes explicit endpoints and picks the preferred server for each side.
  static Future<({ServerConfig? incoming, ServerConfig? outgoing})>
  probeConnections(
    List<DiscoverConnectionInfo> candidates, {
    bool isLogEnabled = false,
  }) async {
    final results = await Future.wait(
      candidates.map((info) => _tryToConnect(info, isLogEnabled: isLogEnabled)),
    );
    final imap = results.firstWhereOrNull(
      (result) => result?.type == ServerType.imap,
    );
    final pop = results.firstWhereOrNull(
      (result) => result?.type == ServerType.pop,
    );
    final smtp = results.firstWhereOrNull(
      (result) => result?.type == ServerType.smtp,
    );
    final incoming = imap != null && imap.isSecureSocket
        ? imap
        : pop != null && pop.isSecureSocket
        ? pop
        : imap ?? pop;
    return (incoming: incoming, outgoing: smtp);
  }

  static Future<ServerConfig?> _tryToConnect(
    DiscoverConnectionInfo info, {
    required bool isLogEnabled,
  }) async {
    try {
      const timeout = Duration(seconds: 10);
      (info.isSecure
              ? await SecureSocket.connect(
                  info.host,
                  info.port,
                  timeout: timeout,
                )
              : await Socket.connect(info.host, info.port, timeout: timeout))
          .destroy();
      if (isLogEnabled) {
        print('success at ${info.host}:${info.port}');
      }
      return ServerConfig(
        hostname: info.host,
        port: info.port,
        type: info.serverType,
        socketType: info.isSecure ? SocketType.ssl : SocketType.starttls,
        usernameType: UsernameType.unknown,
        authentication: Authentication.unknown,
      );
    } on Exception {
      if (isLogEnabled) {
        print('failed at ${info.host}:${info.port}');
      }
      return null;
    }
  }

  static List<DiscoverConnectionInfo> _generateDomainBasedVariations(
    String? baseDomain, [
    List<DiscoverConnectionInfo>? infos,
  ]) {
    infos ??= <DiscoverConnectionInfo>[];
    var host = 'imap.$baseDomain';
    addIncomingVariations(host, infos);
    host = 'mail.$baseDomain';
    addIncomingVariations(host, infos);
    host = 'in.$baseDomain';
    addIncomingVariations(host, infos);
    host = 'pop.$baseDomain';
    addIncomingVariations(host, infos);
    host = 'smtp.$baseDomain';
    addOutgoingVariations(host, infos);
    host = 'out.$baseDomain';
    addOutgoingVariations(host, infos);

    return infos;
  }

  /// Adds common incoming variations
  static void addIncomingVariations(
    String host,
    List<DiscoverConnectionInfo> infos,
  ) {
    infos
      ..add(DiscoverConnectionInfo(host, 993, ServerType.imap, isSecure: true))
      ..add(DiscoverConnectionInfo(host, 143, ServerType.imap, isSecure: false))
      ..add(DiscoverConnectionInfo(host, 995, ServerType.pop, isSecure: true))
      ..add(DiscoverConnectionInfo(host, 110, ServerType.pop, isSecure: false));
  }

  /// Adds common outgoing variations
  static void addOutgoingVariations(
    String host,
    List<DiscoverConnectionInfo> infos,
  ) {
    infos
      ..add(DiscoverConnectionInfo(host, 465, ServerType.smtp, isSecure: true))
      ..add(DiscoverConnectionInfo(host, 587, ServerType.smtp, isSecure: false))
      ..add(DiscoverConnectionInfo(host, 25, ServerType.smtp, isSecure: false));
  }

  /// Parses a Mozilla-compatible autoconfig file
  ///
  /// Compare: https://wiki.mozilla.org/Thunderbird:Autoconfiguration:ConfigFileFormat
  static ClientConfig? parseClientConfig(String definition) {
    if (!definition.trimLeft().startsWith('<')) {
      return null;
    }
    final config = ClientConfig();
    try {
      final document = xml.XmlDocument.parse(definition);
      for (final node in document.children) {
        if (node is xml.XmlElement && node.name.local == 'clientConfig') {
          final versionAttributes = node.attributes.where(
            (a) => a.name.local == 'version',
          );
          config.version = versionAttributes.isNotEmpty
              ? versionAttributes.first.value
              : '1.1';
          final providerNodes = node.children.where(
            (c) => c is xml.XmlElement && c.name.local == 'emailProvider',
          );
          for (final providerNode in providerNodes) {
            if (providerNode is xml.XmlElement) {
              final provider = ConfigEmailProvider();
              // ignore: cascade_invocations
              provider.id = providerNode.getAttribute('id');
              for (final providerChild in providerNode.children) {
                if (providerChild is xml.XmlElement) {
                  switch (providerChild.name.local) {
                    case 'domain':
                      provider.addDomain(providerChild.innerText);
                      break;
                    case 'displayName':
                      provider.displayName = providerChild.innerText;
                      break;
                    case 'displayShortName':
                      provider.displayShortName = providerChild.innerText;
                      break;
                    case 'incomingServer':
                      provider.addIncomingServer(
                        _parseServerConfig(providerChild),
                      );
                      break;
                    case 'outgoingServer':
                      provider.addOutgoingServer(
                        _parseServerConfig(providerChild),
                      );
                      break;
                    case 'documentation':
                      provider.documentationUrl ??= providerChild.getAttribute(
                        'url',
                      );
                      break;
                  }
                }
              }
              config.addEmailProvider(provider);
            }
          }
          break;
        }
      }
    } on xml.XmlException {
      return null;
    }
    if (config.isNotValid) {
      return null;
    }

    return config;
  }

  static ServerConfig _parseServerConfig(xml.XmlElement serverElement) {
    final typeName = serverElement.getAttribute('type');
    final children = serverElement.children
        .whereType<xml.XmlElement>()
        .toList();
    final hostname = children
        .firstWhereOrNull((e) => e.name.local == 'hostname')
        ?.innerText;
    final port = children
        .firstWhereOrNull((e) => e.name.local == 'port')
        ?.innerText;
    final socketTypeName = children
        .firstWhereOrNull((e) => e.name.local == 'socketType')
        ?.innerText;
    final authenticationElements = children
        .where((e) => e.name.local == 'authentication')
        .toList();
    final authenticationName = authenticationElements.isNotEmpty
        ? authenticationElements.first.innerText
        : null;
    final authenticationAlternativeName = authenticationElements.length > 1
        ? authenticationElements.last.innerText
        : null;
    final username = children
        .firstWhereOrNull((e) => e.name.local == 'username')
        ?.innerText;

    final serverType = _serverTypeFromText(typeName);

    int defaultPort() {
      switch (serverType) {
        case ServerType.imap:
          return 143;
        case ServerType.pop:
          return 110;
        case ServerType.smtp:
          return 25;
        default:
          return 0;
      }
    }

    return ServerConfig(
      type: serverType,
      hostname: hostname ?? '',
      port: port != null ? int.tryParse(port) ?? 0 : defaultPort(),
      socketType: _socketTypeFromText(socketTypeName),
      authentication: _authenticationFromText(authenticationName),
      authenticationAlternative: authenticationAlternativeName == null
          ? null
          : _authenticationFromText(authenticationAlternativeName),
      usernameType: _usernameTypeFromText(username),
    );
  }

  static ServerType _serverTypeFromText(String? text) {
    ServerType type;
    switch (text?.toLowerCase()) {
      case 'imap':
        type = ServerType.imap;
        break;
      case 'pop3':
        type = ServerType.pop;
        break;
      case 'smtp':
        type = ServerType.smtp;
        break;
      default:
        type = ServerType.unknown;
    }

    return type;
  }

  static SocketType _socketTypeFromText(String? text) {
    SocketType type;
    switch (text?.toUpperCase()) {
      case 'SSL':
        type = SocketType.ssl;
        break;
      case 'STARTTLS':
        type = SocketType.starttls;
        break;
      case 'PLAIN':
        type = SocketType.plain;
        break;
      default:
        type = SocketType.unknown;
    }

    return type;
  }

  static Authentication _authenticationFromText(String? text) {
    switch (text?.toLowerCase()) {
      case 'oauth2':
        return Authentication.oauth2;
      // cSpell: disable-next-line
      case 'password-cleartext':
        return Authentication.passwordClearText;
      case 'plain':
        return Authentication.plain;
      case 'password-encrypted':
        return Authentication.passwordEncrypted;
      case 'secure':
        return Authentication.secure;
      // cSpell: ignore ntlm
      case 'ntlm':
        return Authentication.ntlm;
      // cSpell: ignore gsapi
      case 'gsapi':
        return Authentication.gsapi;
      case 'client-ip-address':
        return Authentication.clientIpAddress;
      case 'tls-client-cert':
        return Authentication.tlsClientCert;
      case 'smtp-after-pop':
        return Authentication.smtpAfterPop;
      case 'none':
        return Authentication.none;
      default:
        return Authentication.unknown;
    }
  }

  static UsernameType _usernameTypeFromText(String? text) {
    switch (text?.toUpperCase()) {
      case '%EMAILADDRESS%':
        return UsernameType.emailAddress;
      case '%EMAILLOCALPART%':
        return UsernameType.emailLocalPart;
      case '%REALNAME%':
        return UsernameType.realName;
      default:
        return UsernameType.unknown;
    }
  }
}

/// Provides information about a connection
class DiscoverConnectionInfo {
  /// Creates a new info object
  DiscoverConnectionInfo(
    this.host,
    this.port,
    this.serverType, {
    required this.isSecure,
  });

  /// The host
  final String host;

  /// The port
  final int port;

  /// If a SSL connection is used
  final bool isSecure;

  /// The server type
  final ServerType serverType;
}
