import 'package:flutter/material.dart';

import '../features/library/library_page.dart';
import 'theme.dart';

class JustVideoEditorApp extends StatelessWidget {
  const JustVideoEditorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Just Video Editor',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const LibraryPage(),
    );
  }
}
