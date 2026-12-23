import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../vita_theme.dart';
import 'auth_widgets.dart';
import 'registro_screen.dart';

/// Inicio de sesión. No navega al éxito: el `AuthGate` observa la sesión y
/// reconstruye el árbol cuando aparece.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.authService});

  final AuthService? authService;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final AuthService _auth = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();

  bool _cargando = false;
  bool _ocultarPassword = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _cargando = true;
      _error = null;
    });

    try {
      await _auth.signIn(email: _email.text, password: _password.text);
      // El AuthGate detecta la sesión y sustituye esta pantalla.
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  void _irARegistro() {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (_, _, _) => RegistroScreen(authService: _auth),
        transitionsBuilder: (_, anim, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeIn),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 240),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AuthHeader(
                        subtitulo: 'Inicia sesión para continuar',
                      ),
                      const SizedBox(height: 36),

                      if (_error != null) ...[
                        AuthBanner(mensaje: _error!),
                        const SizedBox(height: 16),
                      ],

                      AuthField(
                        controller: _email,
                        label: 'Correo electrónico',
                        icon: Icons.mail_outline_rounded,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        validator: AuthValidators.email,
                        enabled: !_cargando,
                        autofillHints: const [AutofillHints.email],
                      ),
                      const SizedBox(height: 14),

                      AuthField(
                        controller: _password,
                        label: 'Contraseña',
                        icon: Icons.lock_outline_rounded,
                        obscure: _ocultarPassword,
                        textInputAction: TextInputAction.done,
                        validator: AuthValidators.password,
                        enabled: !_cargando,
                        onSubmitted: (_) => _entrar(),
                        autofillHints: const [AutofillHints.password],
                        suffix: IconButton(
                          icon: Icon(
                            _ocultarPassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                          tooltip: _ocultarPassword
                              ? 'Mostrar contraseña'
                              : 'Ocultar contraseña',
                          onPressed: () => setState(
                              () => _ocultarPassword = !_ocultarPassword),
                        ),
                      ),
                      const SizedBox(height: 26),

                      AuthButton(
                        label: 'Iniciar sesión',
                        cargando: _cargando,
                        onPressed: _entrar,
                      ),
                      const SizedBox(height: 22),

                      // Wrap y no Row: con textScale alto o pantallas
                      // estrechas pasa a dos líneas en vez de desbordar.
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '¿No tienes cuenta?',
                            style: TextStyle(
                                color: cs.onSurfaceVariant, fontSize: 13),
                          ),
                          TextButton(
                            onPressed: _cargando ? null : _irARegistro,
                            style: TextButton.styleFrom(
                              foregroundColor: VC.primary,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Regístrate',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
