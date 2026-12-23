import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'data/library.dart';
import 'data/notes_store.dart';
import 'data/pinyin_data.dart';
import 'data/user_store.dart';
import 'theme.dart';
import 'ui/home_page.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await UserStore.instance.load();
  await Library.instance.load();
  await NotesStore.instance.ensureLoaded();
  unawaited(PinyinData.instance.ensureBooks());
  unawaited(PinyinData.instance.ensureSections());
  unawaited(PinyinData.instance.ensureChars());
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );
  runApp(const TcmApp());
}

class TcmApp extends StatelessWidget {
  const TcmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '岐黄古籍',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const HomePage(),
    );
  }
}
