import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'screens/login_screen.dart';
import 'screens/inventario_list_screen.dart';
import 'screens/scanner_screen.dart';
import 'services/api_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await ApiService.loadBaseUrl();
  runApp(const IntranetMobileApp());
}

class IntranetMobileApp extends StatelessWidget {
  const IntranetMobileApp({super.key});

  @override
  Widget build(BuildContext context) {
    final GoRouter _router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => const LoginScreen(),
        ),
        GoRoute(
          path: '/inventarios',
          builder: (context, state) => const InventarioListScreen(),
        ),
        GoRoute(
          path: '/escanner',
          builder: (context, state) {
            final inventarioId = state.extra as int;
            return ScannerScreen(inventarioId: inventarioId);
          },
        ),
      ],
    );

    return MaterialApp.router(
      title: 'Inventario Móvil',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0A2540), // Azul oscuro corporativo
          primary: const Color(0xFF0A2540),
          secondary: const Color(0xFF0073E6),
          surface: const Color(0xFFF8FAFC),
          background: const Color(0xFFF8FAFC),
        ),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0A2540),
          foregroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
        ),
      ),
      routerConfig: _router,
      debugShowCheckedModeBanner: false,
    );
  }
}
