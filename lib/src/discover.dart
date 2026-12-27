import 'client_config.dart';
import 'discover_helper.dart';

/// Helps discovering email connection settings based on an email address.
///
/// Use [discover] to initiate the discovery process.
class Discover {
  Discover._();

  static const _isBrowser = bool.fromEnvironment('dart.library.js_interop');

  /// Tries to discover mail settings for the specified [emailAddress].
  ///
  /// Set [forceSslConnection] to `true` to prefer implicit TLS on standard
  /// ports. This changes connection settings, not the discovery transport;
  /// check [ClientConfig.isFromInsecureSource] before using the result.
  ///
  /// Set [isLogEnabled] to `true` to output debugging information during
  /// the discovery process.
  ///
  /// Set [isWeb] to `true` to skip socket probing. Probing is always skipped
  /// in browsers, even if this argument is omitted.
  static Future<ClientConfig?> discover(
    String emailAddress, {
    bool forceSslConnection = false,
    bool isLogEnabled = false,
    bool isWeb = false,
  }) async {
    final config = await _discover(
      emailAddress,
      isLogEnabled: isLogEnabled,
      isWeb: isWeb || _isBrowser,
    );
    if (forceSslConnection) {
      config?.enforceSecureSockets();
    }
    return config;
  }

  /// Guesses settings for the hosts already known to the caller.
  ///
  /// Probes common IMAP/POP ports on [incomingHost] and SMTP ports on
  /// [outgoingHost]. Each result is `null` when its host is omitted or no
  /// candidate is reachable. Both results are `null` in browsers.
  ///
  /// No credentials are sent. A reachable non-TLS port is assumed to support
  /// STARTTLS; the caller must still verify this when connecting.
  static Future<({ServerConfig? incoming, ServerConfig? outgoing})> probeHosts({
    String? incomingHost,
    String? outgoingHost,
    bool isLogEnabled = false,
  }) async {
    if (_isBrowser) {
      return (incoming: null, outgoing: null);
    }
    return DiscoverHelper.probeHosts(
      incomingHost: incomingHost,
      outgoingHost: outgoingHost,
      isLogEnabled: isLogEnabled,
    );
  }

  static Future<ClientConfig?> _discover(
    String emailAddress, {
    required bool isLogEnabled,
    required bool isWeb,
  }) async {
    // [1] auto-discover from sub-domain,
    // compare: https://developer.mozilla.org/en-US/docs/Mozilla/Thunderbird/Autoconfiguration
    final emailDomain = DiscoverHelper.getDomainFromEmail(emailAddress);
    var config = await DiscoverHelper.discoverFromAutoConfigSubdomain(
      emailAddress,
      domain: emailDomain,
      isLogEnabled: isLogEnabled,
    );
    if (config == null) {
      final mxDomain = await DiscoverHelper.discoverMxDomain(emailDomain);
      _log('mxDomain for [$emailDomain] is [$mxDomain]', isLogEnabled);
      if (mxDomain != null && mxDomain != emailDomain) {
        config = await DiscoverHelper.discoverFromAutoConfigSubdomain(
          emailAddress,
          domain: mxDomain,
          isLogEnabled: isLogEnabled,
        );
      }
      // [5] auto-discover from Mozilla ISP DB:
      // https://developer.mozilla.org/en-US/docs/Mozilla/Thunderbird/Autoconfiguration
      final hasMxDomain = mxDomain != null && mxDomain != emailDomain;
      config ??= await DiscoverHelper.discoverFromIspDb(
        emailDomain,
        isLogEnabled: isLogEnabled,
      );
      if (hasMxDomain) {
        config ??= await DiscoverHelper.discoverFromIspDb(
          mxDomain,
          isLogEnabled: isLogEnabled,
        );
      }

      // try to guess incoming and outgoing server names based on the domain,
      // but only on platforms that support sockets:
      if (!isWeb) {
        final domains = hasMxDomain ? [emailDomain, mxDomain] : [emailDomain];
        config ??= await DiscoverHelper.discoverFromCommonDomains(
          domains,
          isLogEnabled: isLogEnabled,
        );
      }
    }
    return _updateDisplayNames(config, emailDomain);
  }

  static ClientConfig? _updateDisplayNames(
    ClientConfig? config,
    String mailDomain,
  ) {
    final emailProviders = config?.emailProviders;
    if (emailProviders != null && emailProviders.isNotEmpty) {
      for (final provider in emailProviders) {
        if (provider.displayName != null) {
          provider.displayName = provider.displayName!.replaceFirst(
            '%EMAILDOMAIN%',
            mailDomain,
          );
        }
        if (provider.displayShortName != null) {
          provider.displayShortName = provider.displayShortName!.replaceFirst(
            '%EMAILDOMAIN%',
            mailDomain,
          );
        }
      }
    }
    return config;
  }

  static void _log(String text, bool isLogEnabled) {
    if (isLogEnabled) {
      print(text);
    }
  }
}
