import 'package:flutter/material.dart';

import '../../config/supabase_config.dart';
import '../../services/auth_service.dart';
import '../../vita_theme.dart';
import 'login_screen.dart';

/// Protege una pantalla que exige sesión.
///
/// El mecanismo principal de expulsión vive en `VitaApp`, que escucha
/// `onAuthStateChange` por encima del Navigator y reemplaza toda la pila al
/// cerrar sesión. Este guard es la segunda barrera: cubre el caso de que
/// alguien construya la pantalla directamente sin pasar por el flujo normal.
class AuthGuard extends StatefulWidget {
  const AuthGuard({super.key, required this.child, this.authService});

  final Widget child;
  final AuthService? authService;

  @override
  State<AuthGuard> createState() => _AuthGuardState();
}

class _AuthGuardState extends State<AuthGuard> {
  late final AuthService _auth = widget.authService ?? AuthService();
  bool _redirigiendo = false;

  @override
  void initState() {
    super.initState();
    if (!_auth.isLoggedIn) {
      _redirigiendo = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
          (_) => false,
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_redirigiendo) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2.4,
            valueColor: AlwaysStoppedAnimation(VC.primary),
          ),
        ),
      );
    }
    return widget.child;
  }
}

/// Pantalla de error cuando la app se compiló sin las credenciales.
///
/// Evita un crash opaco en el arranque y explica exactamente qué falta.
class ConfiguracionFaltanteScreen extends StatelessWidget {
  const ConfiguracionFaltanteScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.key_off_rounded, size: 40, color: cs.error),
                  const SizedBox(height: 18),
                  Text(
                    'Configuración incompleta',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: VitaColors.of(context).cardSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outline),
                    ),
                    child: SelectableText(
                      SupabaseConfig.faltanCredenciales,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.55,
                        color: cs.onSurfaceVariant,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
