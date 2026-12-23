import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:vita_app/config/prototipo_config.dart';
import 'package:vita_app/main.dart';
import 'package:vita_app/models/perfil.dart';
import 'package:vita_app/screens/auth/auth_widgets.dart';
import 'package:vita_app/vita_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Arranque sin credenciales', () {
    testWidgets('muestra la pantalla de configuración faltante', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = AppSettings();
      await settings.init();

      await tester.pumpWidget(
        VitaApp(settings: settings, configurado: false),
      );
      await tester.pump();

      expect(find.text('Configuración incompleta'), findsOneWidget);
      expect(find.textContaining('dart-define-from-file'), findsOneWidget);
    }, skip: PrototipoConfig.sinLogin); // el prototipo entra directo al splash
  });

  group('AuthValidators', () {
    test('acepta correos válidos y rechaza los inválidos', () {
      expect(AuthValidators.email('ana@utmachala.edu.ec'), isNull);
      expect(AuthValidators.email('  ana@utmachala.edu.ec  '), isNull);
      expect(AuthValidators.email(''), isNotNull);
      expect(AuthValidators.email('ana@'), isNotNull);
      expect(AuthValidators.email('ana.utmachala.edu.ec'), isNotNull);
      expect(AuthValidators.email('@utmachala.edu.ec'), isNotNull);
    });

    test('exige contraseñas de al menos 6 caracteres', () {
      expect(AuthValidators.password('123456'), isNull);
      expect(AuthValidators.password('12345'), isNotNull);
      expect(AuthValidators.password(''), isNotNull);
      expect(AuthValidators.password(null), isNotNull);
    });

    test('exige un nombre de al menos 2 caracteres', () {
      expect(AuthValidators.nombre('Ana'), isNull);
      expect(AuthValidators.nombre('A'), isNotNull);
      expect(AuthValidators.nombre('   '), isNotNull);
    });
  });

  group('Perfil', () {
    test('mapea una fila de la tabla perfiles', () {
      final p = Perfil.fromJson({
        'id': 'uid-1',
        'nombre_display': 'Elkin',
        'rol': 'usuario',
        'idioma_app': 'es_EC',
        'creado_en': '2026-09-14T10:00:00Z',
      });

      expect(p.id, 'uid-1');
      expect(p.nombreDisplay, 'Elkin');
      expect(p.rol, 'usuario');
      expect(p.idiomaApp, 'es_EC');
      expect(p.creadoEn?.year, 2026);
    });

    test('aplica valores por defecto cuando faltan columnas', () {
      final p = Perfil.fromJson({'id': 'uid-2'});

      expect(p.nombreDisplay, '');
      expect(p.rol, Perfil.rolUsuario);
      expect(p.idiomaApp, Perfil.idiomaPorDefecto);
      expect(p.creadoEn, isNull);
      expect(p.displayOrFallback, 'Usuario');
    });

    test('toInsertJson no envía creado_en', () {
      final p = Perfil(
        id: 'uid-3',
        nombreDisplay: 'Ana',
        rol: Perfil.rolUsuario,
        idiomaApp: Perfil.idiomaPorDefecto,
        creadoEn: DateTime.utc(2026),
      );

      expect(p.toInsertJson().containsKey('creado_en'), isFalse);
      expect(p.toJson().containsKey('creado_en'), isTrue);
    });
  });
}
