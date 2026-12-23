import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/perfil.dart';

/// Error de autenticación ya traducido a un mensaje que se puede mostrar.
class AuthFailure implements Exception {
  const AuthFailure(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Resultado de un registro: indica si quedó sesión abierta o si Supabase
/// exige confirmar el correo antes de entrar.
class ResultadoRegistro {
  const ResultadoRegistro({required this.requiereConfirmacion});
  final bool requiereConfirmacion;
}

/// Capa de autenticación sobre Supabase. Es la única parte de la app que
/// conoce el SDK: las pantallas hablan solo con este servicio.
class AuthService {
  AuthService({SupabaseClient? client}) : _clientOverride = client;

  final SupabaseClient? _clientOverride;

  // Se resuelve al usarse, no al construirse: así una subclase de prueba que
  // sobrescriba las operaciones nunca toca Supabase.instance.
  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  static const String _tablaPerfiles = 'perfiles';

  GoTrueClient get _auth => _client.auth;

  User? get currentUser => _auth.currentUser;

  User? getCurrentUser() => currentUser;

  Session? get currentSession => _auth.currentSession;

  bool get isLoggedIn => currentSession != null;

  /// Emite en cada cambio de sesión: inicio, cierre, refresco de token.
  Stream<AuthState> get onAuthStateChange => _auth.onAuthStateChange;

  // ── Operaciones ──────────────────────────────────────────────────

  Future<ResultadoRegistro> signUp({
    required String email,
    required String password,
    required String nombreDisplay,
  }) async {
    final nombre = nombreDisplay.trim();
    try {
      final res = await _auth.signUp(
        email: email.trim(),
        password: password,
        // Queda en user_metadata para que un trigger de la base de datos pueda
        // crear el perfil por su cuenta si el proyecto lo tiene configurado.
        data: {'nombre_display': nombre},
      );

      if (res.session == null) {
        // Confirmación de correo activada: todavía no hay sesión, así que RLS
        // impediría escribir en `perfiles`. El perfil se creará al primer login.
        return const ResultadoRegistro(requiereConfirmacion: true);
      }

      await _asegurarPerfil(nombreDisplay: nombre);
      return const ResultadoRegistro(requiereConfirmacion: false);
    } on AuthException catch (e) {
      throw AuthFailure(_traducir(e));
    } catch (e) {
      throw AuthFailure(_traducirGenerico(e));
    }
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    try {
      await _auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );
      await _asegurarPerfil();
    } on AuthException catch (e) {
      throw AuthFailure(_traducir(e));
    } catch (e) {
      throw AuthFailure(_traducirGenerico(e));
    }
  }

  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on AuthException catch (e) {
      throw AuthFailure(_traducir(e));
    } catch (e) {
      throw AuthFailure(_traducirGenerico(e));
    }
  }

  // ── Perfil ───────────────────────────────────────────────────────

  Future<Perfil?> obtenerPerfil() async {
    final id = currentUser?.id;
    if (id == null) return null;
    try {
      final fila = await _client
          .from(_tablaPerfiles)
          .select()
          .eq('id', id)
          .maybeSingle();
      return fila == null ? null : Perfil.fromJson(fila);
    } on PostgrestException {
      return null;
    }
  }

  /// Crea el perfil si no existe. Es idempotente y no bloquea el login: si el
  /// proyecto ya crea el perfil con un trigger, esto no hace nada.
  Future<Perfil?> _asegurarPerfil({String? nombreDisplay}) async {
    final user = currentUser;
    if (user == null) return null;

    final existente = await obtenerPerfil();
    if (existente != null) return existente;

    final nombre = (nombreDisplay?.trim().isNotEmpty ?? false)
        ? nombreDisplay!.trim()
        : (user.userMetadata?['nombre_display'] as String?)?.trim().isNotEmpty ==
                true
            ? (user.userMetadata!['nombre_display'] as String).trim()
            : _nombreDesdeEmail(user.email);

    final nuevo = Perfil(
      id: user.id,
      nombreDisplay: nombre,
      rol: Perfil.rolUsuario,
      idiomaApp: Perfil.idiomaPorDefecto,
    );

    try {
      final fila = await _client
          .from(_tablaPerfiles)
          .upsert(nuevo.toInsertJson())
          .select()
          .maybeSingle();
      return fila == null ? nuevo : Perfil.fromJson(fila);
    } on PostgrestException {
      // RLS o un trigger pueden rechazar el upsert; no es motivo para impedir
      // el acceso, el perfil se puede reconciliar más tarde.
      return null;
    }
  }

  static String _nombreDesdeEmail(String? email) {
    if (email == null || !email.contains('@')) return 'Usuario';
    final local = email.split('@').first.trim();
    return local.isEmpty ? 'Usuario' : local;
  }

  // ── Traducción de errores ────────────────────────────────────────

  static String _traducir(AuthException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('invalid login credentials')) {
      return 'Correo o contraseña incorrectos.';
    }
    if (msg.contains('email not confirmed')) {
      return 'Debes confirmar tu correo antes de iniciar sesión.';
    }
    if (msg.contains('user already registered') ||
        msg.contains('already been registered')) {
      return 'Ya existe una cuenta con este correo.';
    }
    if (msg.contains('password should be at least')) {
      return 'La contraseña debe tener al menos 6 caracteres.';
    }
    if (msg.contains('unable to validate email') ||
        msg.contains('invalid email')) {
      return 'El correo no tiene un formato válido.';
    }
    if (msg.contains('rate limit') || msg.contains('too many requests')) {
      return 'Demasiados intentos. Espera un momento e inténtalo de nuevo.';
    }
    return e.message;
  }

  static String _traducirGenerico(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network') ||
        msg.contains('connection')) {
      return 'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.';
    }
    if (msg.contains('timeout')) {
      return 'La conexión tardó demasiado. Inténtalo de nuevo.';
    }
    return 'No se pudo completar la operación. Inténtalo de nuevo.';
  }
}
