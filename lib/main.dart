import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'firebase_options.dart';
import 'theme/app_theme.dart';
import 'pages/login_page.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(const RotMeetApp());
}

class RotMeetApp extends StatelessWidget {
  const RotMeetApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RotMeet',
      theme: AppTheme.lightTheme,
      // home: const LoginPage(),
      home: const LoginPage(),
      debugShowCheckedModeBanner: false,
    );
  }
}
