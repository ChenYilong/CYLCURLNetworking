/// Cronet (Chromium's network stack) for Flutter, with IP direct connection.
///
/// A thin wrapper: on Android it calls `com.chenyilong:cylcronet`, on iOS the
/// `CYLCronet` product of the CYLCURLNetworking Swift package. Both are built
/// from the binaries in https://github.com/ChenYilong/CYLCURLNetworking.
library;

import 'package:flutter/services.dart';

/// Engine options. The same fields exist in every platform wrapper.
class CylCronetOptions {
  const CylCronetOptions({
    this.enableQuic = true,
    this.enableHttp2 = true,
    this.enableBrotli = true,
    this.userAgent,
    this.hostMappings = const {},
  });

  final bool enableQuic;
  final bool enableHttp2;
  final bool enableBrotli;
  final String? userAgent;

  /// Host name to IP address, for example from HTTPDNS. TLS still uses the
  /// host name for SNI and certificate checks.
  final Map<String, String> hostMappings;

  Map<String, Object?> toMap() => {
    'enableQuic': enableQuic,
    'enableHttp2': enableHttp2,
    'enableBrotli': enableBrotli,
    'userAgent': userAgent,
    'hostMappings': hostMappings,
  };
}

/// A finished response. Header names are as the platform reports them; a
/// repeated header's values are joined with ", ".
class CylCronetResponse {
  const CylCronetResponse({
    required this.url,
    required this.status,
    required this.headers,
    required this.body,
  });

  factory CylCronetResponse.fromMap(Map<Object?, Object?> map) =>
      CylCronetResponse(
        url: map['url']! as String,
        status: map['status']! as int,
        headers: (map['headers']! as Map<Object?, Object?>).map(
          (k, v) => MapEntry(k! as String, v! as String),
        ),
        body: map['body']! as Uint8List,
      );

  final String url;
  final int status;
  final Map<String, String> headers;
  final Uint8List body;
}

/// The plugin's entry point. All calls go over the `cyl_cronet` method channel.
class CylCronet {
  CylCronet._();

  /// The channel name shared with the Android and iOS sides.
  static const MethodChannel channel = MethodChannel('cyl_cronet');

  /// Starts Cronet. Call once before [request].
  static Future<void> start([
    CylCronetOptions options = const CylCronetOptions(),
  ]) => channel.invokeMethod<void>('start', options.toMap());

  /// Replaces the host-to-IP mapping, for example when HTTPDNS answers.
  ///
  /// iOS changes the running engine; Android builds a new engine (new
  /// requests start without the old engine's open connections).
  static Future<void> setHostMappings(Map<String, String> hostMappings) =>
      channel.invokeMethod<void>('setHostMappings', {
        'hostMappings': hostMappings,
      });

  /// Sends one request through Cronet. Redirects are followed. A network
  /// error throws a [PlatformException] with code `network`.
  static Future<CylCronetResponse> request(
    String url, {
    String method = 'GET',
    Map<String, String> headers = const {},
    Uint8List? body,
  }) async {
    final result = await channel.invokeMethod<Map<Object?, Object?>>(
      'request',
      {'url': url, 'method': method, 'headers': headers, 'body': body},
    );
    return CylCronetResponse.fromMap(result!);
  }
}
