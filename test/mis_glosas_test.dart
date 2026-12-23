import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vita_app/models/glosa_usuario.dart';
import 'package:vita_app/services/auth_service.dart';
import 'package:vita_app/services/glosas_service.dart';
import 'package:vita_app/screens/mis_glosas_screen.dart';
import 'package:vita_app/vita_theme.dart';

class _FakeAuth extends AuthService {
  @override
  bool get isLoggedIn => true;
}

class _FakeGlosas extends GlosasService {
  _FakeGlosas({this.lista = const [], this.fallaCon});

  List<GlosaUsuario> lista;
  final String? fallaCon;
  int eliminadas = 0;
  int consultas = 0;
  final List<String> descartadas = [];

  @override
  Future<List<GlosaUsuario>> listarGlosas() async {
    consultas++;
    if (fallaCon != null) throw GlosaFailure(fallaCon!);
    return lista;
  }

  @override
  Future<void> eliminarGlosa(String id) async => eliminadas++;

  @override
  Future<void> borrarFallida(GlosaUsuario glosa) async {
    descartadas.add(glosa.id);
    lista = lista.where((g) => g.id != glosa.id).toList();
  }
}

GlosaUsuario _g(String nombre,
        {String? calidad,
        int? frames,
        String estado = GlosaUsuario.estadoListo,
        String? titulo,
        List<MensajeVideo> mensajes = const []}) =>
    GlosaUsuario(
      id: nombre,
      usuarioId: 'uid-1',
      nombre: nombre,
      estado: estado,
      calidad: calidad,
      nFrames: frames,
      creadoEn: DateTime.utc(2026, 9, 14),
      tituloProcesado: titulo,
      mensajes: mensajes,
    );

/// Desmonta la pantalla para que no queden temporizadores pendientes.
Future<void> _desmontar(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
}

Widget _app(Widget home, {ThemeMode modo = ThemeMode.light}) => MaterialApp(
      theme: vitaLightTheme,
      darkTheme: vitaDarkTheme,
      themeMode: modo,
      home: home,
    );

void main() {
  testWidgets('empty state cuando no hay glosas', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(),
      authService: _FakeAuth(),
    )));
    await tester.pumpAndSettle();

    expect(find.text('Mis Glosas'), findsOneWidget);
    expect(find.text('Todavía no tienes glosas'), findsOneWidget);
    expect(find.text('Agregar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lista las glosas con calidad y frames', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(lista: [
        _g('HOLA', calidad: 'ALTA', frames: 47),
        _g('MI_GLOSA_1', calidad: 'MEDIA', frames: 60),
        _g('SIN_CALIDAD'),
      ]),
      authService: _FakeAuth(),
    )));
    await tester.pumpAndSettle();

    expect(find.text('HOLA'), findsOneWidget);
    expect(find.text('MI_GLOSA_1'), findsOneWidget);
    expect(find.text('SIN_CALIDAD'), findsOneWidget);
    expect(find.text('ALTA'), findsOneWidget);
    expect(find.text('MEDIA'), findsOneWidget);
    expect(find.textContaining('47 frames'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('muestra error de red en el empty state', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(fallaCon: 'Sin conexión a internet.'),
      authService: _FakeAuth(),
    )));
    await tester.pumpAndSettle();

    expect(find.text('Sin conexión a internet.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
  });

  testWidgets('el menú contextual ofrece renombrar y eliminar',
      (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(lista: [_g('HOLA')]),
      authService: _FakeAuth(),
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('HOLA'));
    await tester.pumpAndSettle();

    expect(find.text('Renombrar'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
  });

  testWidgets('modo desarrollador: "Agregar" ofrece grabar o subir un JSON', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(),
      authService: _FakeAuth(),
      modoDesarrollador: true,
    )));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Agregar'));
    await tester.pumpAndSettle();

    expect(find.text('Grabar seña'), findsOneWidget);
    expect(find.text('Subir archivo JSON'), findsOneWidget);
  });

  testWidgets('sin modo desarrollador no hay "Subir archivo JSON"', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(),
      authService: _FakeAuth(),
      modoDesarrollador: false,
    )));
    await tester.pumpAndSettle();

    expect(find.text('Agregar'), findsNothing);
    expect(find.text('Grabar seña'), findsOneWidget);
    expect(find.text('Subir archivo JSON'), findsNothing);
  });

  testWidgets('un indicador por estado del procesador', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(lista: [
        _g('PENDIENTE', estado: GlosaUsuario.estadoPendiente),
        _g('PROCESANDO', estado: GlosaUsuario.estadoProcesando),
        _g('LISTA', calidad: 'ALTA'),
        _g('RECHAZADA_1', estado: GlosaUsuario.estadoRechazado, titulo: 'No pudimos usar este video.'),
        _g('ERROR_1', estado: GlosaUsuario.estadoError),
      ]),
      authService: _FakeAuth(),
      intervaloRefresco: const Duration(hours: 1),
    )));
    await tester.pump();

    expect(find.text('EN COLA'), findsOneWidget);
    expect(find.text('PROCESANDO'), findsNWidgets(2)); // nombre y estado
    expect(find.text('ALTA'), findsOneWidget);
    expect(find.text('RECHAZADA'), findsOneWidget);
    expect(find.text('ERROR'), findsOneWidget);
    expect(find.text('Procesando tu video…'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await _desmontar(tester);
  });

  testWidgets('rechazada: detalle con los mensajes, "Grabar de nuevo" y "Descartar"', (tester) async {
    final fake = _FakeGlosas(lista: [
      _g('LETRA_A', estado: GlosaUsuario.estadoRechazado, titulo: 'No pudimos usar este video.', mensajes: const [
        MensajeVideo(codigo: 'ANGULO_LATERAL', nivel: 'error', texto: 'Estás grabando de lado.'),
        MensajeVideo(codigo: 'POCA_LUZ', nivel: 'aviso', texto: 'Hay poca luz.'),
      ]),
    ]);
    await tester.pumpWidget(_app(MisGlosasScreen(service: fake, authService: _FakeAuth())));
    await tester.pumpAndSettle();

    await tester.tap(find.text('LETRA_A'));
    await tester.pumpAndSettle();
    expect(find.text('Estás grabando de lado.'), findsOneWidget);
    expect(find.text('Hay poca luz.'), findsOneWidget);
    expect(find.text('Grabar de nuevo'), findsOneWidget);
    expect(find.text('Renombrar'), findsNothing);

    await tester.tap(find.text('Descartar'));
    await tester.pumpAndSettle();
    expect(fake.descartadas, ['LETRA_A']);
    expect(find.text('LETRA_A'), findsNothing);
  });

  testWidgets('en proceso: el menú solo ofrece eliminar', (tester) async {
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: _FakeGlosas(lista: [_g('EN_COLA_1', estado: GlosaUsuario.estadoPendiente)]),
      authService: _FakeAuth(),
      intervaloRefresco: const Duration(hours: 1),
    )));
    await tester.pump();

    await tester.tap(find.text('EN_COLA_1'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar'), findsOneWidget);
    expect(find.text('Renombrar'), findsNothing);
    await _desmontar(tester);
  });

  testWidgets('refresca solo mientras haya videos en proceso', (tester) async {
    final fake = _FakeGlosas(lista: [_g('VIDEO_1', estado: GlosaUsuario.estadoPendiente)]);
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: fake,
      authService: _FakeAuth(),
      intervaloRefresco: const Duration(seconds: 10),
    )));
    await tester.pump();
    expect(fake.consultas, 1);

    await tester.pump(const Duration(seconds: 10));
    expect(fake.consultas, 2);

    // El worker terminó: la siguiente consulta la ve lista y el refresco se detiene.
    fake.lista = [_g('VIDEO_1', calidad: 'ALTA')];
    await tester.pump(const Duration(seconds: 10));
    expect(fake.consultas, 3);
    await tester.pump(const Duration(seconds: 30));
    expect(fake.consultas, 3);
    expect(find.text('ALTA'), findsOneWidget);
  });

  testWidgets('el refresco se detiene al salir de la pantalla', (tester) async {
    final fake = _FakeGlosas(lista: [_g('VIDEO_1', estado: GlosaUsuario.estadoProcesando)]);
    await tester.pumpWidget(_app(MisGlosasScreen(
      service: fake,
      authService: _FakeAuth(),
      intervaloRefresco: const Duration(seconds: 10),
    )));
    await tester.pump();
    await _desmontar(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(fake.consultas, 1);
  });

  testWidgets('eliminar pide confirmación y la respeta', (tester) async {
    final fake = _FakeGlosas(lista: [_g('HOLA')]);
    await tester.pumpWidget(
        _app(MisGlosasScreen(service: fake, authService: _FakeAuth())));
    await tester.pumpAndSettle();

    await tester.tap(find.text('HOLA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar'));
    await tester.pumpAndSettle();

    expect(find.text('Eliminar glosa'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(fake.eliminadas, 0);
  });

  testWidgets('renderiza en modo oscuro sin desbordes', (tester) async {
    await tester.pumpWidget(_app(
      MisGlosasScreen(
        service: _FakeGlosas(lista: [
          _g('UNA_GLOSA_CON_NOMBRE_MUY_LARGO_QUE_PODRIA_DESBORDAR',
              calidad: 'ALTA', frames: 120),
        ]),
        authService: _FakeAuth(),
      ),
      modo: ThemeMode.dark,
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}
