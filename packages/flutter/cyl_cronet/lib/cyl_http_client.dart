/// The OkHttp-style client with a switchable engine for Flutter.
///
/// Same shape as
/// `CYLHttpClient` on Android, `CylHttpClient` on HarmonyOS and `createClient` in React Native. The `CylCronet` API in
/// `cyl_cronet.dart` is unchanged.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

/// Android: any of the three. iOS: the engine is chosen at build time by the Swift package trait (`libcurl` or
/// `Cronet`), so only `defaultEngine` and that engine are accepted.
enum CylEngine { defaultEngine, okhttp, libcurl, cronet }

/// `invalid_argument`, `not_started`, `network`, `canceled`, `timeout`, `already_executed`, `unsupported`.
class CylIOException implements Exception {
  const CylIOException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'CylIOException($code): $message';
}

class CylClientOptions {
  const CylClientOptions({
    this.engine = CylEngine.defaultEngine,
    this.hostMappings = const {},
    this.connectTimeout = const Duration(seconds: 10),
    this.callTimeout = Duration.zero,
    this.followRedirects = true,
  });

  final CylEngine engine;

  /// Host name to IP address (HTTPDNS). Same rules as Android and HarmonyOS, see [checkHostMappings].
  final Map<String, String> hostMappings;

  /// Zero: the engine's default. Cronet has no connect timeout and ignores it.
  final Duration connectTimeout;

  /// Zero: none. Enforced here: the call is cancelled and fails with `timeout`.
  final Duration callTimeout;
  final bool followRedirects;

  Map<String, Object?> toMap() => {
    'engine': engine == CylEngine.defaultEngine ? 'default' : engine.name,
    'hostMappings': hostMappings,
    'connectTimeoutMs': connectTimeout.inMilliseconds,
    'followRedirects': followRedirects,
  };
}

class CylRequest {
  const CylRequest(
    this.url, {
    this.method = 'GET',
    this.headers = const [],
    this.body,
  });

  final String url;
  final String method;

  /// Name and value pairs; a name may repeat.
  final List<MapEntry<String, String>> headers;
  final List<int>? body;

  CylRequest.fromText(
    this.url, {
    this.method = 'POST',
    Map<String, String> headerMap = const {},
    required String text,
  }) : headers = headerMap.entries.toList(),
       body = utf8.encode(text);
}

class CylResponse {
  CylResponse({
    required this.code,
    required this.message,
    required this.url,
    required this.protocol,
    required this.engine,
    required this.headers,
    required this.body,
  });

  factory CylResponse.fromMap(Map<Object?, Object?> map) => CylResponse(
    code: map['code']! as int,
    message: map['message']! as String,
    url: map['url']! as String,
    protocol: map['protocol']! as String,
    engine: map['engine']! as String,
    headers: [
      for (final line
          in (map['headers']! as List<Object?>).cast<List<Object?>>())
        MapEntry(line[0]! as String, line[1]! as String),
    ],
    body: map['body']! as Uint8List,
  );

  final int code;
  final String message;
  final String url;

  /// `http/1.1`, `h2`, `h3`, or empty when the engine cannot tell.
  final String protocol;

  /// The engine that sent the request: `OkHttp`, `libcurl` or `Cronet`.
  final String engine;
  final List<MapEntry<String, String>> headers;
  final Uint8List body;

  bool get isSuccessful => code >= 200 && code < 300;

  /// The last value of a header, by case-insensitive name.
  String? header(String name) {
    final lower = name.toLowerCase();
    for (final line in headers.reversed) {
      if (line.key.toLowerCase() == lower) return line.value;
    }
    return null;
  }

  String text() => utf8.decode(body, allowMalformed: true);
}

/// The native side: the `cyl_http_client` method channel by default; a fake in tests.
abstract class CylHttpTransport {
  Future<int> newClient(Map<String, Object?> config);
  Future<Map<Object?, Object?>> execute(
    int clientId,
    int callId,
    String url,
    String method,
    List<List<String>> headers,
    Uint8List? body,
  );
  Future<void> cancel(int callId);
  Future<void> closeClient(int clientId);
}

class _ChannelTransport implements CylHttpTransport {
  static const MethodChannel _channel = MethodChannel('cyl_http_client');

  Future<T> _call<T>(String method, Map<String, Object?> args) async {
    try {
      final result = await _channel.invokeMethod<T>(method, args);
      return result as T;
    } on PlatformException catch (e) {
      throw CylIOException(e.code, e.message ?? 'request failed');
    } on MissingPluginException {
      throw const CylIOException(
        'unsupported',
        'the cyl_http_client channel is not registered: on Android set the Gradle property cylEnginesVersion, on iOS set the environment variable CYL_NETWORKING_ENGINES and run flutter clean',
      );
    }
  }

  @override
  Future<int> newClient(Map<String, Object?> config) =>
      _call<int>('newClient', config);

  @override
  Future<Map<Object?, Object?>> execute(
    int clientId,
    int callId,
    String url,
    String method,
    List<List<String>> headers,
    Uint8List? body,
  ) => _call<Map<Object?, Object?>>('execute', {
    'clientId': clientId,
    'callId': callId,
    'url': url,
    'method': method,
    'headers': headers,
    'body': body,
  });

  @override
  Future<void> cancel(int callId) => _call<void>('cancel', {'callId': callId});

  @override
  Future<void> closeClient(int clientId) =>
      _call<void>('closeClient', {'clientId': clientId});
}

/// Same rules as `CYLCurlEngine` (Android) and `CylCronet.checkHostMappings` (HarmonyOS): a host may not be empty or
/// contain `:` or white space; an address may not be empty or have white space, brackets, a `%` zone or a port. Host
/// names are lower-cased. Returns the cleaned copy; throws [CylIOException] `invalid_argument`.
Map<String, String> checkHostMappings(Map<String, String> hostMappings) {
  final out = <String, String>{};
  hostMappings.forEach((rawHost, address) {
    final host = rawHost.toLowerCase();
    if (host.isEmpty || RegExp(r'[:\s]').hasMatch(host)) {
      throw CylIOException(
        'invalid_argument',
        'host mapping: bad host name "$rawHost"',
      );
    }
    if (address.isEmpty || RegExp(r'[\s\[\]%]').hasMatch(address)) {
      throw CylIOException(
        'invalid_argument',
        'host mapping: bad address "$address" for $rawHost',
      );
    }
    if (address.contains(':')) {
      final colons = ':'.allMatches(address).length;
      if (colons < 2 || !RegExp(r'^[0-9a-fA-F:.]+$').hasMatch(address)) {
        throw CylIOException(
          'invalid_argument',
          'host mapping: "$address" is not an IP address without a port',
        );
      }
    }
    out[host] = address;
  });
  return out;
}

/// The checks of Android's `CYLRequest.Builder`, so a request fails the same way on every platform.
void checkRequest(CylRequest request) {
  final method = request.method.toUpperCase();
  final hasBody = request.body != null;
  String? problem;
  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(request.url)) {
    problem = 'expected an http or https URL: ${request.url}';
  } else if (!RegExp(r'^[A-Z]+$').hasMatch(method)) {
    problem = 'invalid method: $method';
  } else if (hasBody && (method == 'GET' || method == 'HEAD')) {
    problem = 'method $method must not have a body';
  } else if (!hasBody && const ['POST', 'PUT', 'PATCH'].contains(method)) {
    problem = 'method $method must have a body';
  }
  if (problem != null) throw CylIOException('invalid_argument', problem);
}

/// One request, run once.
class CylCall {
  CylCall._(this._client, this.request);

  final CylHttpClient _client;
  final CylRequest request;
  static int _next = 1;
  final int _id = _next++;
  bool _executed = false;
  bool _canceled = false;
  bool _timedOut = false;

  bool get isExecuted => _executed;
  bool get isCanceled => _canceled;

  /// Throws [CylIOException] (`network`, `canceled`, `timeout`, `already_executed`, ...).
  Future<CylResponse> execute() async {
    if (_executed) {
      throw const CylIOException(
        'already_executed',
        'a call runs once; make a new one',
      );
    }
    _executed = true;
    if (_canceled) throw const CylIOException('canceled', 'canceled');
    final transport = _client._transport;
    Timer? timer;
    // Fails on its own: the native cancel is asynchronous and can take a moment (a transfer in DNS or connect), and it must
    // not delay the timeout.
    final expired = Completer<Never>();
    final timeout = _client.options.callTimeout;
    if (timeout > Duration.zero) {
      timer = Timer(timeout, () {
        _timedOut = true;
        unawaited(transport.cancel(_id));
        expired.completeError(
          const CylIOException('timeout', 'call timed out'),
        );
      });
    }
    try {
      final raw = await Future.any([_send(transport), expired.future]);
      return CylResponse.fromMap(raw);
    } on CylIOException catch (e) {
      if (_timedOut) throw const CylIOException('timeout', 'call timed out');
      if (_canceled && e.code == 'network') {
        throw const CylIOException('canceled', 'canceled');
      }
      rethrow;
    } finally {
      timer?.cancel();
    }
  }

  Future<Map<Object?, Object?>> _send(CylHttpTransport transport) async {
    final clientId = await _client._clientId();
    // cancel() or the timer may have run while the native client was being made: the native side does not know
    // this call yet, so it must not be sent.
    if (_timedOut) throw const CylIOException('timeout', 'call timed out');
    if (_canceled) throw const CylIOException('canceled', 'canceled');
    return transport.execute(
      clientId,
      _id,
      request.url,
      request.method.toUpperCase(),
      [
        for (final h in request.headers) [h.key, h.value],
      ],
      request.body == null ? null : Uint8List.fromList(request.body!),
    );
  }

  void cancel() {
    if (_canceled) return;
    _canceled = true;
    if (_executed) unawaited(_client._transport.cancel(_id));
  }
}

class CylHttpClient {
  /// [transport] is for tests; the default talks to the native plugin.
  CylHttpClient([
    CylClientOptions options = const CylClientOptions(),
    CylHttpTransport? transport,
  ]) : options = CylClientOptions(
         engine: options.engine,
         hostMappings: checkHostMappings(options.hostMappings),
         connectTimeout: options.connectTimeout,
         callTimeout: options.callTimeout,
         followRedirects: options.followRedirects,
       ),
       _transport = transport ?? _ChannelTransport();

  final CylClientOptions options;
  final CylHttpTransport _transport;
  Future<int>? _id;

  CylEngine get engine => options.engine;

  CylCall newCall(CylRequest request) {
    checkRequest(request);
    return CylCall._(this, request);
  }

  Future<int> _clientId() => _id ??= _newClient();

  Future<int> _newClient() async {
    try {
      return await _transport.newClient(options.toMap());
    } catch (_) {
      _id = null; // a failed start is not kept: the next call tries again
      rethrow;
    }
  }

  /// Releases the native client. Calls already sent keep running; cancel them first if needed.
  Future<void> close() async {
    final pending = _id;
    _id = null;
    if (pending == null) return;
    final int id;
    try {
      id = await pending;
    } catch (_) {
      return;
    }
    await _transport.closeClient(id);
  }
}
