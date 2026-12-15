// Run only through run.sh: the host runs the server on port 18443.
import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('IP direct connection through the plugin', (tester) async {
    await expectLater(
      CylCronet.request('https://api.cyl.test:18443/close'),
      throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'not_started')),
    );
    await CylCronet.start(const CylCronetOptions(hostMappings: {'api.cyl.test': '127.0.0.1'}));
    final response = await CylCronet.request('https://api.cyl.test:18443/close', method: 'POST');
    expect(response.status, 200);
    expect(String.fromCharCodes(response.body), 'A:0');

    await CylCronet.setHostMappings({'api.cyl.test': '::1'});
    final moved = await CylCronet.request('https://api.cyl.test:18443/close');
    expect(String.fromCharCodes(moved.body), 'B:0');
  });
}
