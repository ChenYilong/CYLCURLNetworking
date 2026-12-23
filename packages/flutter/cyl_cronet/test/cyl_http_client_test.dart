// UNVERIFIED: written without running Dart. Runs with `flutter test` against a fake transport.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter_test/flutter_test.dart';

class SlowStartTransport extends FakeTransport {
  SlowStartTransport(super.handler, {this.failFirst = false});

  final bool failFirst;
  int starts = 0;

  @override
  Future<int> newClient(Map<String, Object?> config) async {
    await Future<void>.delayed(const Duration(milliseconds: 30));
    starts++;
    if (failFirst && starts == 1) {
      throw const CylIOException('unsupported', 'x');
    }
    return 7;
  }
}

class FakeTransport implements CylHttpTransport {
  FakeTransport(this.handler);

  final Future<Map<Object?, Object?>> Function(String url) handler;
  final calls = <String>[];
  Map<String, Object?>? config;
  List<Object?>? lastExecute;

  @override
  Future<int> newClient(Map<String, Object?> config) async {
    calls.add('newClient');
    this.config = config;
    return 7;
  }

  @override
  Future<Map<Object?, Object?>> execute(
    int clientId,
    int callId,
    String url,
    String method,
    List<List<String>> headers,
    Uint8List? body,
  ) {
    calls.add('execute');
    lastExecute = [clientId, method, headers, body];
    return handler(url);
  }

  @override
  Future<void> cancel(int callId) async => calls.add('cancel');

  @override
  Future<void> closeClient(int clientId) async => calls.add('closeClient');
}

Future<Map<Object?, Object?>> ok(String url) async => {
  'code': 200,
  'message': 'OK',
  'url': url,
  'protocol': 'h2',
  'engine': 'libcurl',
  'headers': [
    ['Content-Type', 'text/plain'],
    ['X', '1'],
    ['x', '2'],
  ],
  'body': Uint8List.fromList(utf8.encode('hi')),
};

void main() {
  test('host mappings follow the Android and HarmonyOS rules', () {
    expect(
      checkHostMappings({'A.Test': '203.0.113.7', 'b.test': '2001:db8::1'}),
      {'a.test': '203.0.113.7', 'b.test': '2001:db8::1'},
    );
    for (final bad in <Map<String, String>>[
      {'': '1.2.3.4'},
      {'a:1': '1.2.3.4'},
      {'a b': '1.2.3.4'},
      {'a': ''},
      {'a': '1.2.3.4:8443'},
      {'a': '[::1]'},
      {'a': '2001:db8::1%wlan0'},
      {'a': 'host:name'},
    ]) {
      expect(
        () => checkHostMappings(bad),
        throwsA(
          isA<CylIOException>().having(
            (e) => e.code,
            'code',
            'invalid_argument',
          ),
        ),
        reason: '$bad',
      );
    }
  });

  test('a call sends the request and reads the response', () async {
    final t = FakeTransport(ok);
    final client = CylHttpClient(
      const CylClientOptions(
        engine: CylEngine.libcurl,
        hostMappings: {'a.test': '203.0.113.7'},
      ),
      t,
    );
    final r = await client
        .newCall(
          CylRequest(
            'https://a.test/x',
            method: 'put',
            headers: [const MapEntry('A', 'b')],
            body: utf8.encode('abc'),
          ),
        )
        .execute();
    expect(t.config!['engine'], 'libcurl');
    expect(t.config!['connectTimeoutMs'], 10000);
    expect(t.lastExecute![1], 'PUT');
    expect(t.lastExecute![2], [
      ['A', 'b'],
    ]);
    expect(r.text(), 'hi');
    expect(r.header('x'), '2');
    expect(r.isSuccessful, true);
    expect(r.engine, 'libcurl');
  });

  test('a call runs once', () async {
    final call = CylHttpClient(
      const CylClientOptions(),
      FakeTransport(ok),
    ).newCall(const CylRequest('https://a.test/'));
    await call.execute();
    expect(
      call.execute(),
      throwsA(
        isA<CylIOException>().having((e) => e.code, 'code', 'already_executed'),
      ),
    );
    expect(call.isExecuted, true);
  });

  test('cancel before execute', () async {
    final call = CylHttpClient(
      const CylClientOptions(),
      FakeTransport(ok),
    ).newCall(const CylRequest('https://a.test/'));
    call.cancel();
    expect(
      call.execute(),
      throwsA(isA<CylIOException>().having((e) => e.code, 'code', 'canceled')),
    );
  });

  test('callTimeout cancels and fails with timeout', () async {
    final t = FakeTransport((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 60));
      throw const CylIOException('canceled', 'x');
    });
    final call = CylHttpClient(
      const CylClientOptions(callTimeout: Duration(milliseconds: 10)),
      t,
    ).newCall(const CylRequest('https://a.test/'));
    await expectLater(
      call.execute(),
      throwsA(isA<CylIOException>().having((e) => e.code, 'code', 'timeout')),
    );
    expect(t.calls, contains('cancel'));
  });

  test(
    'cancel or timeout while the native client is being made sends nothing',
    () async {
      for (final code in ['canceled', 'timeout']) {
        final t = SlowStartTransport(ok);
        final options = code == 'timeout'
            ? const CylClientOptions(callTimeout: Duration(milliseconds: 5))
            : const CylClientOptions();
        final call = CylHttpClient(
          options,
          t,
        ).newCall(const CylRequest('https://a.test/'));
        final done = expectLater(
          call.execute(),
          throwsA(isA<CylIOException>().having((e) => e.code, 'code', code)),
        );
        if (code == 'canceled') call.cancel();
        await done;
        expect(t.calls, isNot(contains('execute')));
      }
    },
  );

  test('request checks match Android', () {
    final client = CylHttpClient(const CylClientOptions(), FakeTransport(ok));
    for (final bad in <CylRequest>[
      const CylRequest(''),
      const CylRequest('ftp://a.test/'),
      const CylRequest('https://a.test/', method: 'G T'),
      const CylRequest('https://a.test/', body: [1]),
      const CylRequest('https://a.test/', method: 'post'),
    ]) {
      expect(
        () => client.newCall(bad),
        throwsA(
          isA<CylIOException>().having(
            (e) => e.code,
            'code',
            'invalid_argument',
          ),
        ),
      );
    }
    client.newCall(const CylRequest('HTTP://a.test/', method: 'delete'));
  });

  test('callTimeout fails even when the native side never settles', () async {
    final t = FakeTransport((_) => Completer<Map<Object?, Object?>>().future);
    final call = CylHttpClient(
      const CylClientOptions(callTimeout: Duration(milliseconds: 10)),
      t,
    ).newCall(const CylRequest('https://a.test/'));
    await expectLater(
      call.execute(),
      throwsA(isA<CylIOException>().having((e) => e.code, 'code', 'timeout')),
    );
    expect(t.calls, contains('cancel'));
  });

  test('a failed newClient is retried', () async {
    final t = SlowStartTransport(ok, failFirst: true);
    final client = CylHttpClient(const CylClientOptions(), t);
    await expectLater(
      client.newCall(const CylRequest('https://a.test/')).execute(),
      throwsA(isA<CylIOException>()),
    );
    await client.newCall(const CylRequest('https://a.test/')).execute();
    expect(t.starts, 2);
    await client.close();
  });

  test('one native client for many calls, closed once', () async {
    final t = FakeTransport(ok);
    final client = CylHttpClient(const CylClientOptions(), t);
    await client.newCall(const CylRequest('https://a.test/1')).execute();
    await client.newCall(const CylRequest('https://a.test/2')).execute();
    await client.close();
    expect(t.calls.where((c) => c == 'newClient').length, 1);
    expect(t.calls.last, 'closeClient');
  });
}
