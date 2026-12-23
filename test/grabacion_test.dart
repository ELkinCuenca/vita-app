import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:vita_app/screens/consejos_grabacion_screen.dart';
import 'package:vita_app/screens/grabar_sena_screen.dart';
import 'package:vita_app/vita_theme.dart';

Widget _app(Widget home) => MaterialApp(theme: vitaLightTheme, home: home);

void main() {
  group('orientacionPermiteGrabar', () {
    test('solo en horizontal, hacia los dos lados', () {
      expect(orientacionPermiteGrabar(DeviceOrientation.landscapeLeft), isTrue);
      expect(orientacionPermiteGrabar(DeviceOrientation.landscapeRight), isTrue);
      expect(orientacionPermiteGrabar(DeviceOrientation.portraitUp), isFalse);
      expect(orientacionPermiteGrabar(DeviceOrientation.portraitDown), isFalse);
    });
  });

  test('límites de la grabación', () {
    expect(duracionMaxima, const Duration(seconds: 15));
    expect(segundosCuentaRegresiva, 3);
    // 15 s a la tasa de bits fijada quedan muy por debajo de los 50 MB del bucket.
    expect(bitrateVideo / 8 * duracionMaxima.inSeconds, lessThan(10 * 1024 * 1024));
  });

  testWidgets('consejos: los siete puntos del protocolo y el botón de grabar', (tester) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(const ConsejosGrabacionScreen()));
    expect(ConsejosGrabacionScreen.consejos, hasLength(7));
    for (final (_, titulo, _) in ConsejosGrabacionScreen.consejos) {
      expect(find.text(titulo), findsOneWidget);
    }
    expect(find.textContaining('20–30°'), findsOneWidget);
    expect(find.textContaining('fuera del cuadro'), findsOneWidget);
    expect(find.text('Empezar a grabar'), findsOneWidget);
  });

  testWidgets('guía de encuadre: marco y rótulos de cabeza y cadera', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SizedBox(width: 800, height: 450, child: GuiaEncuadre())),
    ));
    expect(tester.takeException(), isNull);
    expect(find.text('cabeza'), findsOneWidget);
    expect(find.textContaining('cadera'), findsOneWidget);
    expect(const GuiaEncuadrePainter().shouldRepaint(const GuiaEncuadrePainter()), isFalse);
  });
}
