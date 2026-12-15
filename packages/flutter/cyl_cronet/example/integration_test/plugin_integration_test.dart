// Runs on a device: flutter test integration_test (needs network access).
import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a request goes through Cronet', (tester) async {
    await CylCronet.start();
    final response = await CylCronet.request('https://www.google.com/');
    expect(response.status, 200);
  });
}
