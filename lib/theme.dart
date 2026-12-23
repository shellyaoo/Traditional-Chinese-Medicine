import 'package:material_ui/material_ui.dart';

/// 宣纸底色与朱砂、黛青配色
const Color kPaper = Color(0xFFF7F1E4);
const Color kPaperDeep = Color(0xFFEFE6D2);
const Color kInk = Color(0xFF26211B);
const Color kInkSoft = Color(0xFF6B6255);
const Color kCinnabar = Color(0xFF9C3B2E);
const Color kJade = Color(0xFF2F6B58);

/// 阅读器三套配色
class ReaderPalette {
  const ReaderPalette(this.name, this.bg, this.text, this.soft);

  final String name;
  final Color bg;
  final Color text;
  final Color soft;
}

const List<ReaderPalette> readerPalettes = <ReaderPalette>[
  ReaderPalette('米黄', Color(0xFFF4ECD8), Color(0xFF2C2620), Color(0xFF8A7E6C)),
  ReaderPalette('素白', Color(0xFFFDFCF8), Color(0xFF221F1C), Color(0xFF8C8880)),
  ReaderPalette('夜间', Color(0xFF14151A), Color(0xFFBDB8AC), Color(0xFF6C6A63)),
];

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: kJade,
    brightness: Brightness.light,
  ).copyWith(
    surface: kPaper,
    primary: kJade,
    secondary: kCinnabar,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: kPaper,
    appBarTheme: const AppBarTheme(
      backgroundColor: kPaper,
      surfaceTintColor: Colors.transparent,
      foregroundColor: kInk,
      centerTitle: true,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: kInk,
        letterSpacing: 2,
      ),
    ),
    textTheme: const TextTheme(
      titleLarge: TextStyle(color: kInk, fontWeight: FontWeight.w600),
      bodyMedium: TextStyle(color: kInk),
      bodySmall: TextStyle(color: kInkSoft),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: kPaperDeep,
      indicatorColor: kJade.withValues(alpha: 0.14),
      labelTextStyle: WidgetStateProperty.all(
        const TextStyle(fontSize: 12, color: kInk),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: kPaperDeep,
      side: BorderSide.none,
      labelStyle: const TextStyle(fontSize: 13, color: kInkSoft),
      selectedColor: kJade.withValues(alpha: 0.16),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    dividerTheme: DividerThemeData(
      color: kInk.withValues(alpha: 0.08),
      thickness: 0.7,
      space: 1,
    ),
  );
}

/// 正文使用的衬线体
const String kSerifFamily = 'serif';
