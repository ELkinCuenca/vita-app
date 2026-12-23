import 'package:flutter_test/flutter_test.dart';

import 'package:vita_app/services/unity_protocolo.dart';

void main() {
  group('glosaGz', () {
    test('antepone prefijo y nombre', () {
      expect(UnityProtocolo.glosaGz('MAS_VAR02', '/data/c/MAS_VAR02.ab.json.gz'),
          'VITA_GLOSA_GZ:MAS_VAR02:/data/c/MAS_VAR02.ab.json.gz');
    });

    test('una ruta con ":" se recupera intacta', () {
      const ruta = r'C:\cache\glosas\BANCO.3f2a.json.gz';
      final leido = UnityProtocolo.leerGlosaGz(UnityProtocolo.glosaGz('BANCO', ruta));
      expect(leido, isNotNull);
      expect(leido!.nombre, 'BANCO');
      expect(leido.ruta, ruta);
    });

    test('rechaza nombres que romperían el separador', () {
      for (final malo in ['', 'A:B', 'A,B', 'A B', 'BANCO.json']) {
        expect(() => UnityProtocolo.glosaGz(malo, '/x.json.gz'),
            throwsArgumentError, reason: malo);
      }
    });

    test('rechaza una ruta vacía', () {
      expect(() => UnityProtocolo.glosaGz('BANCO', ' '), throwsArgumentError);
    });

    test('leerGlosaGz devuelve null si no es un VITA_GLOSA_GZ o le falta algo', () {
      expect(UnityProtocolo.leerGlosaGz('VITA_PLAY:BANCO'), isNull);
      expect(UnityProtocolo.leerGlosaGz('VITA_GLOSA_GZ::/x'), isNull);
      expect(UnityProtocolo.leerGlosaGz('VITA_GLOSA_GZ:BANCO'), isNull);
      expect(UnityProtocolo.leerGlosaGz('VITA_GLOSA_GZ:BANCO:'), isNull);
    });
  });

  group('leerTimingGz', () {
    test('lee la traza de TraductorAPI.RecibirGlosaGz', () {
      final t = UnityProtocolo.leerTimingGz(
          '[VITA-TIMING] GZ BANCO_VAR02 base=BANCO gunzip=12ms parse=48ms chars=812345');
      expect(t, isNotNull);
      expect(t!.archivo, 'BANCO_VAR02');
      expect(t.base, 'BANCO');
      expect(t.gunzipMs, 12);
      expect(t.parseMs, 48);
    });

    test('base "-" (stub o sin clave) queda en null', () {
      expect(UnityProtocolo.leerTimingGz('[VITA-TIMING] GZ A base=- gunzip=1ms parse=2ms')!.base, isNull);
    });

    test('otras trazas no son de GZ', () {
      expect(UnityProtocolo.leerTimingGz('[VITA-TIMING] T_A 1234ms — VITA_PLAY: A'), isNull);
    });
  });

  group('leerErrorGz', () {
    test('separa el archivo por el primer ":" y conserva la causa entera', () {
      final e = UnityProtocolo.leerErrorGz('VITA_ERROR:GZ:BANCO_VAR02:gzip:InvalidDataException')!;
      expect(e.archivo, 'BANCO_VAR02');
      expect(e.causa, 'gzip:InvalidDataException');
    });

    test('archivo vacío (formato) y otros errores', () {
      expect(UnityProtocolo.leerErrorGz('VITA_ERROR:GZ::formato')!.archivo, '');
      expect(UnityProtocolo.leerErrorGz('VITA_ERROR:PLAY:vacio'), isNull);
    });
  });

  group('play', () {
    test('une los tokens con coma, incluidas las letras', () {
      expect(UnityProtocolo.play(['BANCO', 'LETRA:A', 'LETRA:B', 'IR']),
          'VITA_PLAY:BANCO,LETRA:A,LETRA:B,IR');
    });

    test('rechaza lista vacía, tokens vacíos o con coma', () {
      expect(() => UnityProtocolo.play([]), throwsArgumentError);
      expect(() => UnityProtocolo.play(['BANCO', ' ']), throwsArgumentError);
      expect(() => UnityProtocolo.play(['A,B']), throwsArgumentError);
    });
  });

  group('parsear', () {
    test('VITA_READY', () {
      expect(UnityProtocolo.parsear('VITA_READY'), isA<GlosasListas>());
    });

    test('VITA_ANIMATION_DONE', () {
      expect(UnityProtocolo.parsear('VITA_ANIMATION_DONE'),
          isA<AnimacionTerminada>());
    });

    test('UNITY_READY no se confunde con VITA_READY', () {
      expect(UnityProtocolo.parsear('UNITY_READY'), isA<UnityListo>());
    });

    test('VITA_GLOSA_START normaliza la glosa', () {
      expect(
        UnityProtocolo.parsear('VITA_GLOSA_START: banco \n'),
        isA<GlosaIniciada>().having((m) => m.glosa, 'glosa', 'BANCO'),
      );
    });

    test('VITA_GLOSA_START sin glosa es desconocido', () {
      expect(UnityProtocolo.parsear('VITA_GLOSA_START:'),
          isA<MensajeDesconocido>());
    });

    test('las trazas de tiempo conservan el texto', () {
      const traza = '[VITA-TIMING] T_A 1234ms';
      expect(
        UnityProtocolo.parsear(traza),
        isA<TrazaTiempo>().having((m) => m.texto, 'texto', traza),
      );
    });

    test('lo demás es desconocido y se conserva', () {
      expect(
        UnityProtocolo.parsear('VITA_READY_EXTRA'),
        isA<MensajeDesconocido>()
            .having((m) => m.texto, 'texto', 'VITA_READY_EXTRA'),
      );
    });
  });
}
