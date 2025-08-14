//main.dart
import 'package:flutter/material.dart';
import 'package:waste_less_chef/started.dart';

void main() {
  runApp(MyApp());
}

//lisha

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Main Page',
      home: WelcomeScreen(),
    );
  }
}

