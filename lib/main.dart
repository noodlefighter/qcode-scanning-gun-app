import 'package:flutter/material.dart';

void main() {
  runApp(const MinimalApp());
}

class MinimalApp extends StatelessWidget {
  const MinimalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        appBar: AppBar(
          title: const Text('qcode_scanning_gun_app'),
        ),
        body: const Center(
          child: Text(
            'Minimal launch test',
            style: TextStyle(fontSize: 22),
          ),
        ),
      ),
    );
  }
}
