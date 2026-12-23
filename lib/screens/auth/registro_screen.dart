import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../vita_theme.dart';
import 'auth_widgets.dart';

/// Creación de cuenta. Si Supabase abre sesión al registrar, el `AuthGate`
/// continúa al flujo normal; si el proyecto exige confirmar el correo, se
/// informa y se vuelve al login.
class RegistroScreen extends StatefulWidget {
  const RegistroScreen({super.key, this.authService});

  final AuthService? authService;

  @override
  State<RegistroScreen> createState() => _RegistroScreenState();
}

class _RegistroScreenState extends State<RegistroScreen> {
  late final AuthService _auth = widget.authService ?? AuthService();
  final _formKey = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmar = TextEditingController();

  bool _cargando = false;
  bool _ocultarPassword = true;
  String? _error;
  String? _aviso;

  @override
  void dispose() {
    _nombre.dispose();
    _email.dispose();
    _password.dispose();
    _confirmar.dispose();
    super.dispose();
  }

  String? _validarConfirmacion(String? v) {
    if ((v ?? '').isEmpty) return 'Repite la contraseña';
    if (v != _password.text) return 'Las contraseñas no coinciden';
    return null;
  }

  Future<void> _crearCuenta() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _cargando = true;
      _error = null;
      _aviso = null;
    });

    try {
      final res = await _auth.signUp(
        email: _email.text,
        password: _password.text,
        nombreDisplay: _nombre.text,
      );

      if (!mounted) return;

      if (res.requiereConfirmacion) {
        setState(() {
          _aviso = 'Cuenta creada. Revisa tu correo para confirmarla y '
              'después inicia sesión.';
        });
      }
      // Si quedó sesión abierta, el AuthGate sustituye el árbol y lleva al
      // flujo normal (onboarding la primera vez, luego el traductor).
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() => _error = e.mensaje);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: _cargando ? null : () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const AuthHeader(subtitulo: 'Crea tu cuenta'),
                      const SizedBox(height: 32),

                      if (_error != null) ...[
                        AuthBanner(mensaje: _error!),
                        const SizedBox(height: 16),
                      ],
                      if (_aviso != null) ...[
                        AuthBanner(mensaje: _aviso!, esError: false),
                        const SizedBox(height: 16),
                      ],

                      AuthField(
                        controller: _nombre,
                        label: 'Nombre',
                        icon: Icons.person_outline_rounded,
                        keyboardType: TextInputType.name,
                        textInputAction: TextInputAction.next,
                        validator: AuthValidators.nombre,
                        enabled: !_cargando,
                        autofillHints: const [AutofillHints.name],
                      ),
                      const SizedBox(height: 14),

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
                        textInputAction: TextInputAction.next,
                        validator: AuthValidators.password,
                        enabled: !_cargando,
                        autofillHints: const [AutofillHints.newPassword],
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
                      const SizedBox(height: 14),

                      AuthField(
                        controller: _confirmar,
                        label: 'Confirmar contraseña',
                        icon: Icons.lock_reset_rounded,
                        obscure: _ocultarPassword,
                        textInputAction: TextInputAction.done,
                        validator: _validarConfirmacion,
                        enabled: !_cargando,
                        onSubmitted: (_) => _crearCuenta(),
                      ),
                      const SizedBox(height: 10),

                      Text(
                        'Mínimo 6 caracteres.',
                        style:
                            TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                      ),
                      const SizedBox(height: 22),

                      AuthButton(
                        label: 'Crear cuenta',
                        cargando: _cargando,
                        onPressed: _crearCuenta,
                      ),
                      const SizedBox(height: 18),

                      // Wrap y no Row: con textScale alto o pantallas
                      // estrechas pasa a dos líneas en vez de desbordar.
                      Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '¿Ya tienes cuenta?',
                            style: TextStyle(
                                color: cs.onSurfaceVariant, fontSize: 13),
                          ),
                          TextButton(
                            onPressed:
                                _cargando ? null : () => Navigator.pop(context),
                            style: TextButton.styleFrom(
                              foregroundColor: VC.primary,
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text(
                              'Inicia sesión',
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
