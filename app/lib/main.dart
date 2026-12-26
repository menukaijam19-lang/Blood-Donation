import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'push.dart';
import 'role.dart';
import 'screens.dart';
import 'widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Push.I.init();
  Session.I.init();
  runApp(const BloodBankApp());
}

class BloodBankApp extends StatelessWidget {
  const BloodBankApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: brandRed,
      primary: brandRed,
      surface: Colors.white,
    );
    return MaterialApp(
      title: 'Blood Bank',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFFF7F5F3),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F5F3),
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Colors.grey.shade300),
          ),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: Colors.white,
          indicatorColor: brandRed.withValues(alpha: .12),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
        ),
      ),
      home: ListenableBuilder(
        listenable: Session.I,
        builder: (context, _) {
          final s = Session.I;
          if (!s.ready) {
            return const Scaffold(
              body: Center(
                child: Icon(Icons.water_drop, color: brandRed, size: 56),
              ),
            );
          }
          if (!s.loggedIn) return const AuthScreen();
          // new users (and users from before v1.7) choose once
          if (s.mode == null && !s.isAdmin) return const RoleScreen();
          return const HomeShell();
        },
      ),
    );
  }
}
