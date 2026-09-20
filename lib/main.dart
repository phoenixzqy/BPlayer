import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'app/bplayer_app.dart';
import 'app/services.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  try {
    final services = await AppServices.create();
    runApp(BPlayerApp(services: services));
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text(
                'BPlayer could not initialize audio or local storage. Check write permissions and ensure the complete application bundle, including DLLs and data, is present.',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
