import 'package:flutter/material.dart';

import '../../vita_theme.dart';

/// Marca de la app reutilizada por Login y Registro — mismo tratamiento que
/// el splash: círculo con degradado primario→secundario.
class AuthHeader extends StatelessWidget {
  const AuthHeader({super.key, required this.subtitulo});

  final String subtitulo;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      children: [
        Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              colors: [VC.primary, VC.secondary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: VC.primary.withValues(alpha: 0.35),
                blurRadius: 24,
                spreadRadius: 2,
              ),
            ],
          ),
          child: const Icon(Icons.sign_language_rounded,
              color: Colors.white, size: 36),
        ),
        const SizedBox(height: 20),
        Text(
          'V.I.T.A.',
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            color: cs.onSurface,
            letterSpacing: 7,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          subtitulo,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            color: cs.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ],
    );
  }
}

/// Campo de texto con el estilo de la app. El `inputDecorationTheme` global ya
/// aporta el relleno y el radio de 28; aquí solo se añade el icono y el label.
class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.controller,
    required this.label,
    required this.icon,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.validator,
    this.onSubmitted,
    this.enabled = true,
    this.suffix,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String label;
  final IconData icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final String? Function(String?)? validator;
  final void Function(String)? onSubmitted;
  final bool enabled;
  final Widget? suffix;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextFormField(
      controller: controller,
      obscureText: obscure,
      enabled: enabled,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      validator: validator,
      onFieldSubmitted: onSubmitted,
      autofillHints: autofillHints,
      style: TextStyle(color: cs.onSurface, fontSize: 15),
      decoration: InputDecoration(
        hintText: label,
        prefixIcon: Icon(icon, size: 20, color: cs.onSurfaceVariant),
        suffixIcon: suffix,
        errorStyle: const TextStyle(fontSize: 12),
      ),
    );
  }
}

/// Botón principal con estado de carga.
class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.cargando = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: FilledButton(
        onPressed: cargando ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: VC.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: VC.primary.withValues(alpha: 0.5),
          disabledForegroundColor: Colors.white70,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(28),
          ),
        ),
        child: cargando
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation(Colors.white),
                ),
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.3,
                ),
              ),
      ),
    );
  }
}

/// Aviso en línea para errores y confirmaciones.
class AuthBanner extends StatelessWidget {
  const AuthBanner({super.key, required this.mensaje, this.esError = true});

  final String mensaje;
  final bool esError;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = esError ? cs.error : VC.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            esError ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              mensaje,
              style: TextStyle(color: color, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

/// Validadores compartidos por Login y Registro.
abstract final class AuthValidators {
  static final _email = RegExp(r'^[\w.\-+]+@[\w\-]+(\.[\w\-]+)+$');

  static String? email(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return 'Ingresa tu correo electrónico';
    if (!_email.hasMatch(s)) return 'El correo no tiene un formato válido';
    return null;
  }

  static String? password(String? v) {
    final s = v ?? '';
    if (s.isEmpty) return 'Ingresa tu contraseña';
    if (s.length < 6) return 'Debe tener al menos 6 caracteres';
    return null;
  }

  static String? nombre(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return 'Ingresa tu nombre';
    if (s.length < 2) return 'El nombre es demasiado corto';
    return null;
  }
}
