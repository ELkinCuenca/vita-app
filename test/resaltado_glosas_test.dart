import 'package:flutter_test/flutter_test.dart';
import 'package:vita_app/services/resaltado_glosas.dart';

/// Simula la pantalla: aplica los VITA_GLOSA_START en orden y devuelve las
/// posiciones resaltadas.
List<int> resaltar(List<String> franja, List<String> avisos) {
  var siguiente = 0;
  final resaltadas = <int>[];
  for (final a in avisos) {
    final i = posicionGlosaIniciada(franja, a, siguiente);
    if (i >= 0) {
      resaltadas.add(i);
      siguiente = i + 1;
    }
  }
  return resaltadas;
}

void main() {
  test('glosa repetida: el segundo TENER resalta su posición, no la primera',
      () {
    const franja = ['TENER', 'COMER', 'HAMBRE', 'TENER', 'NO'];
    expect(resaltar(franja, franja), [0, 1, 2, 3, 4]);
  });

  test('glosas que Unity se salta (no encontradas) no desordenan el resto', () {
    const franja = ['YO', 'XYZ', 'TENER', 'XYZ', 'TENER'];
    expect(resaltar(franja, ['YO', 'TENER', 'TENER']), [0, 2, 4]);
  });

  test('los deletreos no se emparejan y no rompen el orden', () {
    const franja = ['[fui]', 'BANCO', 'BANCO'];
    expect(resaltar(franja, ['BANCO', 'BANCO']), [1, 2]);
    expect(posicionGlosaIniciada(['[pan]', 'PAN'], 'PAN', 0), 1);
  });

  test('Unity avisa con la glosa base (sin _VARnn) y normalizada', () {
    expect(posicionGlosaIniciada(['CAFE_VAR02'], 'CAFE', 0), 0);
    expect(posicionGlosaIniciada(['como-esta'], 'COMO_ESTA', 0), 0);
    expect(claveGlosaUnity(' banco de la vivienda '), 'BANCO_DE_LA_VIVIENDA');
    expect(claveGlosaUnity('_HOLA__VAR03_'), 'HOLA');
  });

  test('aviso que no está en la franja: -1 y la franja no cambia', () {
    expect(posicionGlosaIniciada(['HOLA'], 'ADIOS', 0), -1);
    expect(posicionGlosaIniciada(['HOLA'], 'HOLA', 1), -1);
  });

  group('deletreos y su pausa', () {
    // "me llamo Juárez Carrillo Muñoz": la franja del PLN y los avisos de Unity.
    const franja = ['[Juárez]', '[Carrillo]', '[Muñoz]', 'YO', 'LLAMAR'];

    test('la primera palabra deletreada abre la frase sin pausa: se empieza a buscar en 1', () {
      expect(inicioBusqueda(franja), 1);
      expect(inicioBusqueda(['YO', '[Ana]']), 0);
      expect(inicioBusqueda([]), 0);
    });

    test('cada pausa resalta el deletreo siguiente y las glosas siguen en orden', () {
      var desde = inicioBusqueda(franja);
      final vistos = <int>[];
      for (final aviso in ['PAUSA_DELETREO', 'PAUSA_DELETREO', 'YO', 'LLAMAR']) {
        final i = aviso == glosaPausaDeletreo
            ? posicionDeletreoSiguiente(franja, desde)
            : posicionGlosaIniciada(franja, aviso, desde);
        vistos.add(i);
        if (i >= 0) desde = i + 1;
      }
      expect(vistos, [1, 2, 3, 4]);
    });

    test('sin más deletreos por delante: -1', () {
      expect(posicionDeletreoSiguiente(['HOLA', '[Ana]'], 2), -1);
    });
  });
}
