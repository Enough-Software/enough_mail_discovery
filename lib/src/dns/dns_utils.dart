import 'dart:convert';

import '../http_helper.dart';
import 'resolve_response.dart';
import 'rrecord.dart';
import 'rrecord_type.dart';

/// Supported DNS API providers
enum DnsApiProvider {
  /// https://dns.google.com/resolve
  google,

  ///https://cloudflare-dns.com/dns-query
  cloudflare,
}

/// Helper class for dns record lookups
///
/// Migrated from https://github.com/Ephenodrom/Dart-Basic-Utils to
/// ensure compatibility with Flutter web.
class DnsUtils {
  DnsUtils._();

  /// Base url for each dns resolver
  ///
  static const _dnsApiProviderUrl = {
    DnsApiProvider.google: 'https://dns.google.com/resolve',
    DnsApiProvider.cloudflare: 'https://cloudflare-dns.com/dns-query',
  };

  /// Lookup for records of the given [type] and [name].
  /// It also supports [dnssec]
  ///
  static Future<List<RRecord>?> lookupRecord(
    String name,
    RRecordType type, {
    bool dnssec = false,
    DnsApiProvider provider = DnsApiProvider.google,
  }) async {
    final uri = Uri.parse(_dnsApiProviderUrl[provider]!).replace(
      queryParameters: {
        'name': name,
        'type': _getTypeFromType(type),
        'dnssec': '$dnssec',
      },
    );
    final body = await HttpHelper.get(
      uri,
      headers: const {'Accept': 'application/dns-json'},
    );
    if (body == null) {
      return null;
    }
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic>) {
        return ResolveResponse.fromJson(json).answer;
      }
    } on FormatException {
      return null;
      // The generated decoder casts fields from this untrusted response.
      // ignore: avoid_catching_errors
    } on TypeError {
      return null;
    }
    return null;
  }

  static String _getTypeFromType(RRecordType type) =>
      rRecordTypeToInt(type).toString();

  ///
  /// Converts the given number [type] to a [RRecordType] enum.
  ///
  static RRecordType intToRRecordType(int type) =>
      _intToRRecordType[type] ?? RRecordType.A;

  ///
  /// Converts the given type to a decimal number
  ///
  static int rRecordTypeToInt(RRecordType type) => _rRecordTypeToInt[type] ?? 1;

  ///
  /// Map from [RRecordType] enum to number
  ///
  static const _rRecordTypeToInt = {
    RRecordType.A: 1,
    RRecordType.AAAA: 28,
    RRecordType.ANY: 255,
    RRecordType.CAA: 257,
    RRecordType.CDS: 59,
    RRecordType.CERT: 37,
    RRecordType.CNAME: 5,
    RRecordType.DNAME: 39,
    RRecordType.DNSKEY: 48,
    RRecordType.DS: 43,
    RRecordType.HINFO: 13,
    RRecordType.IPSECKEY: 45,
    RRecordType.MX: 15,
    RRecordType.NAPTR: 35,
    RRecordType.NS: 2,
    RRecordType.NSEC: 47,
    RRecordType.NSEC3PARAM: 51,
    RRecordType.PTR: 12,
    RRecordType.RP: 17,
    RRecordType.RRSIG: 46,
    RRecordType.SOA: 6,
    RRecordType.SPF: 99,
    RRecordType.SRV: 33,
    RRecordType.SSHFP: 44,
    RRecordType.TLSA: 52,
    RRecordType.TXT: 16,
    RRecordType.WKS: 11,
  };

  ///
  /// Map from number to [RRecordType] enum
  ///
  static final _intToRRecordType = _rRecordTypeToInt.map(
    (k, v) => MapEntry(v, k),
  );

  /// Reverse lookup for the given [ip] to determine a hostname.
  ///
  /// This reverses the given [ip], adds ".in-addr.arpa" / ".ip6.arpa" and
  /// tries to fetch a PTR record for the generated name.
  ///
  /// Will return null, if no IP address is given or no PTR is found.
  ///
  static Future<List<RRecord>?> reverseDns(
    String ip, {
    DnsApiProvider provider = DnsApiProvider.google,
  }) async {
    final reverse = getReverseAddr(ip);
    return reverse == null
        ? null
        : lookupRecord(reverse, RRecordType.PTR, provider: provider);
  }

  ///
  /// Reverses the given [ip] address. Will return null if the given [ip] is not
  /// an IP address.
  ///
  /// Example :
  /// 172.217.22.14 => 14.22.217.172.in-addr.arpa
  /// 2a00:1450:4001:81a::200e => e.0.0.2.a.1.8.1.0.0.4.0.5.4.1.0.0.a.2.ip6.arpa
  ///
  static String? getReverseAddr(String ip) {
    if (ip.contains('.')) {
      return '${ip.split('.').reversed.join('.')}.in-addr.arpa';
    } else if (ip.contains(':')) {
      return '${ip.split(':').join().split('').reversed.join('.')}.ip6.arpa';
    } else {
      return null;
    }
  }

  ///
  /// Converts the record to the BIND representation.
  ///
  static String toBind(RRecord record) {
    final sb = StringBuffer()..write(record.name);
    if (sb.length < 8) {
      sb.write('\t');
    }
    if (sb.length < 16) {
      sb.write('\t');
    }
    sb
      ..write('\t')
      ..write(record.ttl)
      ..write('\tIN\t')
      ..write(
        intToRRecordType(
          record.rType,
        ).toString().substring('RRecordType.'.length),
      )
      ..write('\t')
      ..write('\"')
      ..write(record.data)
      ..write('\"');
    return sb.toString();
  }
}
