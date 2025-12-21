import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:rotmeet/pages/admin/admin_page.dart';
import 'firebase_options.dart';
import 'theme/app_theme.dart';
import 'pages/login_page.dart';
import 'pages/admin/admin_page.dart';
import 'pages/driver_page.dart';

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
      home: const AdminPage(),
      debugShowCheckedModeBanner: false,
    );
  }
}
