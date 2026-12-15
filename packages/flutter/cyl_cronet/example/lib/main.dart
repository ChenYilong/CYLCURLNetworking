import 'package:cyl_curl_networking/cyl_curl_networking.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  String _status = 'Starting Cronet...';

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    String status;
    try {
      await CylCronet.start();
      final response = await CylCronet.request('https://www.google.com/');
      status = 'HTTP ${response.status}, ${response.body.length} bytes';
    } on PlatformException catch (e) {
      status = 'Failed: ${e.code} ${e.message}';
    }
    if (!mounted) return;
    setState(() => _status = status);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('cyl_cronet example')),
        body: Center(child: Text(_status)),
      ),
    );
  }
}
