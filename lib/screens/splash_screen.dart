import 'package:flutter/material.dart';
import 'package:flutter_embed_unity/flutter_embed_unity.dart';
import '../config/prototipo_config.dart';
import '../vita_theme.dart';
import '../vita_settings.dart';
import 'traductor_screen.dart';
import 'onboarding_screen.dart';
import 'auth/auth_gate.dart';

class SplashScreen extends StatefulWidget {
  final AppSettings settings;
  const SplashScreen({super.key, required this.settings});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _scale = Tween<double>(begin: 0.86, end: 1.0)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _ctrl.forward();
    // Fallback: navigate after 4 s if UNITY_READY never fires.
    Future.delayed(const Duration(milliseconds: 4000), _navigate);
  }

  void _onUnityMessage(String msg) {
    if (msg == 'UNITY_READY') _navigate();
  }

  void _navigate() {
    if (!mounted || _navigated) return;
    _navigated = true;
    final Widget inicio = widget.settings.onboardingCompleto
        ? TraductorScreen(settings: widget.settings)
        : OnboardingScreen(settings: widget.settings);
    // AuthGuard: segunda barrera por si se llega aquí sin sesión.
    // En el APK prototipo (VITA_SIN_LOGIN) no hay Supabase ni sesión.
    final Widget dest =
        PrototipoConfig.sinLogin ? inicio : AuthGuard(child: inicio);
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => dest,
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
        transitionDuration: const Duration(milliseconds: 450),
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Stack(
        children: [
          Offstage(child: EmbedUnity(onMessageFromUnity: _onUnityMessage)),
          Center(
        child: FadeTransition(
          opacity: _fade,
          child: ScaleTransition(
            scale: _scale,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Logo circular con gradiente
                Container(
                  width: 92,
                  height: 92,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [VC.primary, VC.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: VC.primary.withValues(alpha: 0.45),
                        blurRadius: 32,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.sign_language_rounded,
                    color: Colors.white,
                    size: 46,
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  'V.I.T.A.',
                  style: TextStyle(
                    fontSize: 46,
                    fontWeight: FontWeight.w800,
                    color: cs.onSurface,
                    letterSpacing: 11,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'INTÉRPRETE VIRTUAL DE LENGUA DE SEÑAS',
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurfaceVariant,
                    letterSpacing: 2.2,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
          ),
        ],
      ),
    );
  }
}
