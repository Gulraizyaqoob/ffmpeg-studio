import 'package:flutter/material.dart';
import 'screens/home_screen.dart';

void main() {
  runApp(const FFmpegStudioApp());
}

class FFmpegStudioApp extends StatelessWidget {
  const FFmpegStudioApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'FFmpeg Studio',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}
