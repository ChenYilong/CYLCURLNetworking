import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(CylCronet.channel, (call) async {
      calls.add(call);
      if (call.method == 'request') {
        final args = call.arguments as Map<Object?, Object?>;
        if (args['url'] == 'https://fail.example/') {
          throw PlatformException(code: 'network', message: 'boom');
        }
        return {
          'url': args['url'],
          'status': 200,
          'headers': {'content-type': 'text/plain'},
          'body': Uint8List.fromList('ok'.codeUnits),
        };
      }
      return null;
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(CylCronet.channel, null));

  test('start sends every option', () async {
    await CylCronet.start(
      const CylCronetOptions(
        enableQuic: false,
        userAgent: 'ua',
        hostMappings: {'api.example.com': '1.2.3.4'},
      ),
    );
    expect(calls.single.method, 'start');
    expect(calls.single.arguments, {
      'enableQuic': false,
      'enableHttp2': true,
      'enableBrotli': true,
      'userAgent': 'ua',
      'hostMappings': {'api.example.com': '1.2.3.4'},
    });
  });

  test('setHostMappings wraps the map', () async {
    await CylCronet.setHostMappings({'a.example': '::1'});
    expect(calls.single.method, 'setHostMappings');
    expect(calls.single.arguments, {
      'hostMappings': {'a.example': '::1'},
    });
  });

  test('request decodes the response', () async {
    final response = await CylCronet.request(
      'https://api.example.com/',
      method: 'POST',
      headers: {'x': 'y'},
      body: Uint8List.fromList([1, 2]),
    );
    expect(response.status, 200);
    expect(response.headers, {'content-type': 'text/plain'});
    expect(String.fromCharCodes(response.body), 'ok');
    expect((calls.single.arguments as Map)['method'], 'POST');
  });

  test('a network error is a PlatformException', () async {
    expect(
      CylCronet.request('https://fail.example/'),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'network')),
    );
  });
}
