import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:cyl_cronet_example/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the response status', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      CylCronet.channel,
      (call) async => call.method == 'request'
          ? {
              'url': 'https://www.google.com/',
              'status': 200,
              'headers': <String, String>{},
              'body': Uint8List(3),
            }
          : null,
    );
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    expect(find.textContaining('HTTP 200, 3 bytes'), findsOneWidget);
  });
}
