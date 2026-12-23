import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vita_app/services/auth_service.dart';
import 'package:vita_app/screens/auth/login_screen.dart';
import 'package:vita_app/screens/auth/registro_screen.dart';
import 'package:vita_app/vita_theme.dart';

/// Doble de prueba: sobrescribe las operaciones de red, así que nunca llega a
/// tocar `Supabase.instance` (que no está inicializado en los tests).
class _FakeAuthService extends AuthService {
  _FakeAuthService({this.fallaCon, this.requiereConfirmacion = false});

  final String? fallaCon;
  final bool requiereConfirmacion;

  int signInCalls = 0;
  int signUpCalls = 0;
  String? ultimoEmail;
  String? ultimoNombre;

  @override
  Future<void> signIn({required String email, required String password}) async {
    signInCalls++;
    ultimoEmail = email;
    if (fallaCon != null) throw AuthFailure(fallaCon!);
  }

  @override
  Future<ResultadoRegistro> signUp({
    required String email,
    required String password,
    required String nombreDisplay,
  }) async {
    signUpCalls++;
    ultimoEmail = email;
    ultimoNombre = nombreDisplay;
    if (fallaCon != null) throw AuthFailure(fallaCon!);
    return ResultadoRegistro(requiereConfirmacion: requiereConfirmacion);
  }
}

Widget _app(Widget home) => MaterialApp(
      theme: vitaLightTheme,
      darkTheme: vitaDarkTheme,
      home: home,
    );

void main() {
  group('LoginScreen', () {
    testWidgets('renderiza los campos y el enlace a registro', (tester) async {
      await tester.pumpWidget(_app(LoginScreen(authService: _FakeAuthService())));

      expect(find.text('V.I.T.A.'), findsOneWidget);
      expect(find.text('Inicia sesión para continuar'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Correo electrónico').first,
          findsOneWidget);
      expect(find.text('Iniciar sesión'), findsOneWidget);
      expect(find.text('¿No tienes cuenta?'), findsOneWidget);
      expect(find.text('Regístrate'), findsOneWidget);
    });

    testWidgets('no llama al servicio si el formulario es inválido',
        (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(LoginScreen(authService: fake)));

      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(fake.signInCalls, 0);
      expect(find.text('Ingresa tu correo electrónico'), findsOneWidget);
      expect(find.text('Ingresa tu contraseña'), findsOneWidget);
    });

    testWidgets('valida el formato del correo', (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(LoginScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'no-es-correo');
      await tester.enterText(find.byType(TextFormField).at(1), '123456');
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(fake.signInCalls, 0);
      expect(find.text('El correo no tiene un formato válido'), findsOneWidget);
    });

    testWidgets('envía las credenciales cuando el formulario es válido',
        (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(LoginScreen(authService: fake)));

      await tester.enterText(
          find.byType(TextFormField).at(0), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(1), 'secreta123');
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(fake.signInCalls, 1);
      expect(fake.ultimoEmail, 'ana@utmachala.edu.ec');
    });

    testWidgets('muestra el error de credenciales incorrectas', (tester) async {
      final fake = _FakeAuthService(fallaCon: 'Correo o contraseña incorrectos.');
      await tester.pumpWidget(_app(LoginScreen(authService: fake)));

      await tester.enterText(
          find.byType(TextFormField).at(0), 'ana@utmachala.edu.ec');
      // Debe pasar la validación local para que se llame al servicio.
      await tester.enterText(find.byType(TextFormField).at(1), 'claveMala1');
      await tester.tap(find.text('Iniciar sesión'));
      await tester.pumpAndSettle();

      expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    });

    testWidgets('navega a la pantalla de registro', (tester) async {
      await tester.pumpWidget(_app(LoginScreen(authService: _FakeAuthService())));

      await tester.tap(find.text('Regístrate'));
      await tester.pumpAndSettle();

      expect(find.byType(RegistroScreen), findsOneWidget);
      expect(find.text('Crea tu cuenta'), findsOneWidget);
    });
  });

  group('RegistroScreen', () {
    testWidgets('exige que las contraseñas coincidan', (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(RegistroScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(2), 'secreta123');
      await tester.enterText(find.byType(TextFormField).at(3), 'otra456');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(fake.signUpCalls, 0);
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
    });

    testWidgets('exige contraseña de al menos 6 caracteres', (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(RegistroScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(2), '123');
      await tester.enterText(find.byType(TextFormField).at(3), '123');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(fake.signUpCalls, 0);
      expect(find.text('Debe tener al menos 6 caracteres'), findsOneWidget);
    });

    testWidgets('crea la cuenta con datos válidos', (tester) async {
      final fake = _FakeAuthService();
      await tester.pumpWidget(_app(RegistroScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'Ana Pérez');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(2), 'secreta123');
      await tester.enterText(find.byType(TextFormField).at(3), 'secreta123');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(fake.signUpCalls, 1);
      expect(fake.ultimoNombre, 'Ana Pérez');
      expect(fake.ultimoEmail, 'ana@utmachala.edu.ec');
    });

    testWidgets('avisa cuando hay que confirmar el correo', (tester) async {
      final fake = _FakeAuthService(requiereConfirmacion: true);
      await tester.pumpWidget(_app(RegistroScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(2), 'secreta123');
      await tester.enterText(find.byType(TextFormField).at(3), 'secreta123');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Revisa tu correo'), findsOneWidget);
    });

    testWidgets('muestra el error de correo ya registrado', (tester) async {
      final fake =
          _FakeAuthService(fallaCon: 'Ya existe una cuenta con este correo.');
      await tester.pumpWidget(_app(RegistroScreen(authService: fake)));

      await tester.enterText(find.byType(TextFormField).at(0), 'Ana');
      await tester.enterText(
          find.byType(TextFormField).at(1), 'ana@utmachala.edu.ec');
      await tester.enterText(find.byType(TextFormField).at(2), 'secreta123');
      await tester.enterText(find.byType(TextFormField).at(3), 'secreta123');
      await tester.tap(find.text('Crear cuenta'));
      await tester.pumpAndSettle();

      expect(find.text('Ya existe una cuenta con este correo.'), findsOneWidget);
    });
  });

  group('Tema', () {
    testWidgets('el login se renderiza en modo oscuro', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: vitaLightTheme,
          darkTheme: vitaDarkTheme,
          themeMode: ThemeMode.dark,
          home: LoginScreen(authService: _FakeAuthService()),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Iniciar sesión'), findsOneWidget);
    });
  });
}
