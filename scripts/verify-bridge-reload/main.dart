import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter/widgets.dart';

// See server.py. 10.0.2.2 is the host of the emulator.
const base = 'http://10.0.2.2:18555';

Future<String> ask(String path) async {
  final http = HttpClient();
  try {
    final response = await (await http.getUrl(Uri.parse('$base$path'))).close();
    return await response.transform(utf8.decoder).join();
  } finally {
    http.close();
  }
}

Future<void> report(String message) => ask('/report?m=${Uri.encodeQueryComponent(message)}');

void outcome(String name, Future<CylResponse> call) => unawaited(
  call.then(
    (r) => report('$name answered ${r.code} ${r.body.length} bytes'),
    onError: (Object e) => report('$name failed ${e is CylIOException ? e.code : e}'),
  ),
);

Future<void> run() async {
  final [engine, boot] = (await ask('/next')).split(' ');
  if (engine == 'done') return;
  if (engine == 'cronet') {
    await CylCronet.start().catchError((Object e) => report('start failed $e'));
  }
  final client = CylHttpClient(CylClientOptions(engine: CylEngine.values.byName(engine)));
  CylCall get(String path) => client.newCall(CylRequest('$base$path'));
  if (boot == '1') {
    outcome('old-$engine', get('/slow?tag=old-$engine&s=15').execute());
    await Future<void>.delayed(const Duration(seconds: 3));
  } else {
    final second = get('/slow?tag=new-$engine&s=30'); // the first call of this run: call number 1 again
    outcome('new-$engine', second.execute());
    final fast = await get('/fast?tag=$engine').execute();
    await report('fast-$engine ${fast.code} ${fast.text()}');
    await Future<void>.delayed(const Duration(seconds: 16));
    await report('cancel new-$engine');
    second.cancel();
    await Future<void>.delayed(const Duration(seconds: 3));
  }
  await report('restart'); // server.py sends the hot restart
}

void main() {
  runApp(const Directionality(textDirection: TextDirection.ltr, child: Center(child: Text('reload check'))));
  unawaited(run().catchError((Object e) => report('app error $e')));
}
