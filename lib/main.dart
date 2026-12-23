import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'config/prototipo_config.dart';
import 'config/supabase_config.dart';
import 'services/secure_session_storage.dart';
import 'screens/auth/auth_gate.dart';
import 'screens/auth/login_screen.dart';
import 'screens/splash_screen.dart';
import 'vita_settings.dart';
import 'vita_theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final settings = AppSettings();
  await settings.init();

  // APK prototipo: sin Supabase ni login (ver PrototipoConfig).
  if (PrototipoConfig.sinLogin) {
    runApp(VitaApp(settings: settings, configurado: false));
    return;
  }

  if (!SupabaseConfig.isConfigured) {
    runApp(VitaApp(settings: settings, configurado: false));
    return;
  }

  // Restaura la sesión persistida antes del primer frame, de modo que
  // `isLoggedIn` ya sea fiable cuando se decide la pantalla inicial.
  await Supabase.initialize(
    url: SupabaseConfig.url,
    publishableKey: SupabaseConfig.anonKey,
    authOptions: FlutterAuthClientOptions(
      localStorage: SecureSessionStorage(),
    ),
  );

  runApp(VitaApp(settings: settings, configurado: true));
}

class VitaApp extends StatefulWidget {
  const VitaApp({
    super.key,
    required this.settings,
    required this.configurado,
  });

  final AppSettings settings;
  final bool configurado;

  @override
  State<VitaApp> createState() => _VitaAppState();
}

class _VitaAppState extends State<VitaApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<AuthState>? _authSub;
  bool _haySesion = false;

  @override
  void initState() {
    super.initState();
    if (!widget.configurado) return;

    final auth = Supabase.instance.client.auth;
    _haySesion = auth.currentSession != null;

    // El listener vive por encima del Navigator, así que sobrevive a los
    // pushReplacement de las pantallas y puede reiniciar la pila entera.
    _authSub = auth.onAuthStateChange.listen(_onAuthState);
  }

  void _onAuthState(AuthState state) {
    final hay = state.session != null;
    if (hay == _haySesion) return;
    _haySesion = hay;

    final nav = _navigatorKey.currentState;
    if (nav == null) return;

    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (_) => hay
            ? SplashScreen(settings: widget.settings)
            : const LoginScreen(),
      ),
      (_) => false,
    );
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Widget _pantallaInicial() {
    if (PrototipoConfig.sinLogin) return SplashScreen(settings: widget.settings);
    if (!widget.configurado) return const ConfiguracionFaltanteScreen();
    return _haySesion
        ? SplashScreen(settings: widget.settings)
        : const LoginScreen();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (_, _) => MaterialApp(
        title: 'VITA',
        debugShowCheckedModeBanner: false,
        navigatorKey: _navigatorKey,
        themeMode: widget.settings.themeMode,
        theme: vitaLightTheme,
        darkTheme: vitaDarkTheme,
        home: _pantallaInicial(),
      ),
    );
  }
}
