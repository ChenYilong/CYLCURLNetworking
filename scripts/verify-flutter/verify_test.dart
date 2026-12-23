// Run only through run.sh: the host runs the server on port 18443, and run.sh passes the package trait under test
// as --dart-define=EXPECTED_ENGINE=libcurl or Cronet.
import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const expectedEngine = String.fromEnvironment('EXPECTED_ENGINE');
const base = 'https://api.cyl.test:18443';
const jsonTarget = '$base/json';
const toA = {'api.cyl.test': '127.0.0.1'};
const toB = {'api.cyl.test': '::1'};

CylHttpClient clientFor(
  Map<String, String> mappings, {
  bool followRedirects = true,
  Duration callTimeout = Duration.zero,
}) => CylHttpClient(
  CylClientOptions(
    hostMappings: mappings,
    followRedirects: followRedirects,
    callTimeout: callTimeout,
  ),
);

Future<CylResponse> get(CylHttpClient client, String url) =>
    client.newCall(CylRequest(url)).execute();

/// The error code of a call that must fail; `resolved` when it does not.
Future<String> codeOf(Future<Object?> call) async {
  try {
    await call;
    return 'resolved';
  } on CylIOException catch (e) {
    return e.code;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('IP direct connection through the plugin', (tester) async {
    await expectLater(
      CylCronet.request('https://api.cyl.test:18443/close'),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'not_started'),
      ),
    );
    await CylCronet.start(const CylCronetOptions(hostMappings: toA));
    final response = await CylCronet.request(
      'https://api.cyl.test:18443/close',
      method: 'POST',
    );
    expect(response.status, 200);
    expect(String.fromCharCodes(response.body), 'A:0');

    await CylCronet.setHostMappings(toB);
    final moved = await CylCronet.request('https://api.cyl.test:18443/close');
    expect(String.fromCharCodes(moved.body), 'B:0');
    await CylCronet.setHostMappings(toA);
  });

  testWidgets('get with a host mapping', (tester) async {
    final client = clientFor(toA);
    final r = await get(client, jsonTarget);
    expect(r.code, 200);
    expect(r.isSuccessful, isTrue);
    expect(r.text(), contains('"server":"A"'));
    expect(r.engine, expectedEngine);
    await client.close();
  });

  testWidgets('post body', (tester) async {
    final client = clientFor(toA);
    final r = await client
        .newCall(CylRequest.fromText(jsonTarget, text: 'hello'))
        .execute();
    expect(r.code, 200);
    expect(r.text(), contains('"length":5'));
    await client.close();
  });

  testWidgets('message is the reason phrase', (tester) async {
    final client = clientFor(toA);
    expect((await get(client, jsonTarget)).message, 'OK');
    final missing = await get(client, '$base/status404');
    expect(missing.code, 404);
    expect(missing.message, 'Not Found');
    await client.close();
  });

  testWidgets('response headers', (tester) async {
    final client = clientFor(toA);
    final r = await get(client, '$base/lower');
    expect(r.headers, isNotEmpty);
    expect(r.header('X-Lower-Case'), 'yes');
    expect(r.header('content-length'), '${r.body.length}');
    await client.close();
  });

  testWidgets('protocol', (tester) async {
    final client = clientFor(toA);
    final r = await get(client, jsonTarget);
    // The local server speaks HTTP/1.1. Cronet's wrapper does not report the protocol (documented).
    expect(r.protocol, expectedEngine == 'libcurl' ? 'http/1.1' : '');
    await client.close();
  });

  testWidgets('final URL after a redirect', (tester) async {
    final client = clientFor(toA);
    final absolute = await get(client, '$base/goto?url=$jsonTarget');
    expect(absolute.code, 200);
    expect(absolute.url, jsonTarget);
    final relative = await get(client, '$base/redirect');
    expect(relative.url, '$base/after-redirect-close');
    await client.close();
  });

  testWidgets('redirects off', (tester) async {
    final client = clientFor(toA, followRedirects: false);
    final call = client.newCall(CylRequest('$base/goto?url=$jsonTarget'));
    if (expectedEngine == 'Cronet') {
      // Cronet's wrapper always follows: the client says so instead of ignoring the setting.
      expect(await codeOf(call.execute()), 'unsupported');
    } else {
      final r = await call.execute();
      expect(r.code, 302);
      expect(r.header('location'), jsonTarget);
      expect(r.url, '$base/goto?url=$jsonTarget');
    }
    await client.close();
  });

  testWidgets('cancel', (tester) async {
    final client = clientFor(toA);
    final call = client.newCall(CylRequest('$base/slow')); // answers after 5 s
    final clock = Stopwatch()..start();
    final outcome = codeOf(call.execute());
    await Future<void>.delayed(const Duration(milliseconds: 300));
    call.cancel();
    expect(await outcome, 'canceled');
    expect(clock.elapsedMilliseconds, lessThan(2500));
    await client.close();
  });

  testWidgets('call timeout', (tester) async {
    final client = clientFor(
      toA,
      callTimeout: const Duration(milliseconds: 500),
    );
    final clock = Stopwatch()..start();
    expect(await codeOf(get(client, '$base/slow')), 'timeout');
    expect(clock.elapsedMilliseconds, lessThan(2500));
    // The client is still usable: only the call stopped.
    expect((await get(client, jsonTarget)).code, 200);
    await client.close();
  });

  testWidgets('second client', (tester) async {
    final first = clientFor(toA);
    final second = clientFor(toB);
    expect((await get(first, jsonTarget)).text(), contains('"server":"A"'));
    expect((await get(second, jsonTarget)).text(), contains('"server":"B"'));
    expect(
      (await get(first, jsonTarget)).text(),
      contains('"server":"A"'),
      reason: 'the second client must not change the first',
    );
    await second.close();
    await first.close();
    // A client made after the others were closed, and after CylCronet.start.
    final third = clientFor(toB);
    expect((await get(third, jsonTarget)).text(), contains('"server":"B"'));
    await third.close();
  });
}
