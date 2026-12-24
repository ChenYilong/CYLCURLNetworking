// Run only through restart.sh (run.sh with MODE=restart): the app of the hot restart check. The first start sends a slow
// request and reports it; restart.py (through restart.sh) then does a full restart (app.restart, fullRestart) and the second start must
// be able to use new clients. The app reports to the local server as the path of a request. restart.sh passes the port
// as --dart-define=PORT=<port> and the package trait under test as --dart-define=EXPECTED_ENGINE=libcurl or Cronet.
import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter/material.dart';

const expectedEngine = String.fromEnvironment('EXPECTED_ENGINE');
const port = String.fromEnvironment('PORT', defaultValue: '18443');
const base = 'https://api.cyl.test:$port';
const toA = {'api.cyl.test': '127.0.0.1'};

CylHttpClient newClient() =>
    CylHttpClient(const CylClientOptions(hostMappings: toA));

String clean(String text) => text
    .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
    .substring(0, text.length > 90 ? 90 : text.length);

Future<void> report(CylHttpClient client, String path) =>
    client.newCall(CylRequest('$base/$path-close')).execute();

Future<String> newClientWorks() async {
  final client = newClient();
  try {
    final r = await client.newCall(CylRequest('$base/json')).execute();
    if (r.code != 200 || !r.text().contains('"server":"A"')) {
      throw StateError('${r.code} ${r.text()}');
    }
    if (r.engine != expectedEngine) {
      throw StateError('engine ${r.engine}, expected $expectedEngine');
    }
    return 'engine_${r.engine}';
  } finally {
    await client.close();
  }
}

Future<String> cancelWorks() async {
  final client = newClient();
  try {
    final call = client.newCall(CylRequest('$base/slow'));
    final outcome = call.execute().then<String>(
      (_) => 'resolved',
      onError: (Object e) => e is CylIOException ? e.code : '$e',
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    call.cancel();
    final code = await outcome;
    if (code != 'canceled') {
      throw StateError('code $code');
    }
    return 'canceled';
  } finally {
    await client.close();
  }
}

Future<void> verify() async {
  // The Cronet engine needs its start; libcurl ignores it. Both starts of the app call it.
  if (expectedEngine == 'Cronet') {
    await CylCronet.start(const CylCronetOptions(hostMappings: toA));
  }
  final client = newClient();
  final once = (await client.newCall(CylRequest('$base/once-close')).execute())
      .text();
  if (once == 'first') {
    // A request in flight; restart.py restarts the app after it sees the report.
    client
        .newCall(CylRequest('$base/slow-watch'))
        .execute()
        .then<void>((_) {}, onError: (Object _) {});
    await Future<void>.delayed(const Duration(seconds: 1));
    await report(client, 'fl-restart-1-started');
    return;
  }
  final cases = <String, Future<String> Function()>{
    'new-client': newClientWorks,
    'cancel': cancelWorks,
  };
  for (final entry in cases.entries) {
    var verdict = 'PASS';
    var detail = '';
    try {
      detail = await entry.value();
    } on Object catch (e) {
      verdict = 'FAIL';
      detail = '$e';
    }
    await report(client, 'fl-restart-2-${entry.key}-$verdict-${clean(detail)}');
  }
  await report(client, 'fl-restart-done-${cases.length}');
}

void main() {
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('restart check'))),
    ),
  );
  verify();
}
