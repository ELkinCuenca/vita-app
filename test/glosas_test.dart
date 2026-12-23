import 'package:flutter_test/flutter_test.dart';
import 'package:vita_app/models/glosa_usuario.dart';

void main() {
  group('validarNombre', () {
    test('acepta el formato del corpus oficial', () {
      expect(GlosaUsuario.validarNombre('MI_GLOSA_1'), isNull);
      expect(GlosaUsuario.validarNombre('HOLA'), isNull);
      expect(GlosaUsuario.validarNombre('GLOSA123'), isNull);
      expect(GlosaUsuario.validarNombre('  HOLA  '), isNull);
    });

    test('rechaza minúsculas, espacios, acentos y símbolos', () {
      expect(GlosaUsuario.validarNombre('mi_glosa'), isNotNull);
      expect(GlosaUsuario.validarNombre('MI GLOSA'), isNotNull);
      expect(GlosaUsuario.validarNombre('MAÑANA'), isNotNull);
      expect(GlosaUsuario.validarNombre('MI-GLOSA'), isNotNull);
      expect(GlosaUsuario.validarNombre(''), isNotNull);
      expect(GlosaUsuario.validarNombre(null), isNotNull);
    });

    test('rechaza nombres demasiado largos', () {
      expect(GlosaUsuario.validarNombre('A' * 60), isNull);
      expect(GlosaUsuario.validarNombre('A' * 61), isNotNull);
    });
  });

  group('sugerirNombre', () {
    test('normaliza un nombre de archivo a formato de glosa', () {
      expect(GlosaUsuario.sugerirNombre('mi glosa-1.json'), 'MI_GLOSA_1');
      expect(GlosaUsuario.sugerirNombre('HOLA.json'), 'HOLA');
      expect(GlosaUsuario.sugerirNombre('buenos   dias.json'), 'BUENOS_DIAS');
      expect(GlosaUsuario.sugerirNombre('__raro__.json'), 'RARO');
    });

    test('la sugerencia siempre pasa la validación', () {
      for (final n in ['mi glosa-1.json', 'a.b.c.json', 'Test 99.json']) {
        final s = GlosaUsuario.sugerirNombre(n);
        expect(GlosaUsuario.validarNombre(s), isNull, reason: '$n -> $s');
      }
    });
  });

  group('rutas de Storage', () {
    test('usa storage_path de la fila cuando existe', () {
      final g = GlosaUsuario(
        id: '1',
        usuarioId: 'uid-abc',
        nombre: 'RENOMBRADA',
        estado: GlosaUsuario.estadoListo,
        storagePath: 'uid-abc/glosas/NOMBRE_VIEJO.json',
      );
      // La fila manda: no se re-deriva desde el nombre actual.
      expect(g.rutaEfectiva, 'uid-abc/glosas/NOMBRE_VIEJO.json');
    });

    test('cae a la ruta convencional en filas sin storage_path', () {
      final g = GlosaUsuario(
        id: '1',
        usuarioId: 'uid-abc',
        nombre: 'MI_GLOSA',
        estado: GlosaUsuario.estadoListo,
      );
      expect(g.rutaEfectiva, 'uid-abc/glosas/MI_GLOSA.json');
    });

    test('el UID es el primer segmento, como exige la política del bucket', () {
      final r = GlosaUsuario.rutaPara('uid-abc', 'MI_GLOSA');
      expect(r, 'uid-abc/glosas/MI_GLOSA.json');
      expect(r.split('/').first, 'uid-abc');
    });

    test('fromJson lee storage_path', () {
      final g = GlosaUsuario.fromJson({
        'id': 1,
        'usuario_id': 'u',
        'nombre': 'A',
        'storage_path': 'u/glosas/A.json',
      });
      expect(g.storagePath, 'u/glosas/A.json');
      expect(g.rutaEfectiva, 'u/glosas/A.json');
    });

    test('toInsertJson incluye storage_path cuando está presente', () {
      final j = GlosaUsuario(
        id: '',
        usuarioId: 'u',
        nombre: 'A',
        estado: 'listo',
        storagePath: 'u/glosas/A.json',
      ).toInsertJson();
      expect(j['storage_path'], 'u/glosas/A.json');
    });
  });

  group('fromJson', () {
    test('mapea una fila completa', () {
      final g = GlosaUsuario.fromJson({
        'id': 7,
        'usuario_id': 'uid-1',
        'nombre': 'HOLA',
        'estado': 'listo',
        'calidad': 'ALTA',
        'n_frames': 47,
        'creado_en': '2026-09-14T10:00:00Z',
        'notas_usuario': 'prueba',
      });
      expect(g.id, '7');
      expect(g.nombre, 'HOLA');
      expect(g.calidad, 'ALTA');
      expect(g.nFrames, 47);
      expect(g.creadoEn?.year, 2026);
    });

    test('tolera columnas ausentes', () {
      final g = GlosaUsuario.fromJson({'id': 1, 'usuario_id': 'u'});
      expect(g.estado, GlosaUsuario.estadoListo);
      expect(g.calidad, isNull);
      expect(g.nFrames, isNull);
    });

    test('lee el resultado del procesador de video', () {
      final g = GlosaUsuario.fromJson({
        'id': 'f1',
        'usuario_id': 'u',
        'nombre': 'LETRA_A',
        'estado': 'rechazado',
        'calidad': 'RECHAZAR',
        'storage_video_path': 'u/videos/abc.mp4',
        'procesado_en': '2026-10-13T12:00:00Z',
        'mensajes': {
          'titulo': 'No pudimos usar este video.',
          'mensajes': [
            {'codigo': 'ANGULO_LATERAL', 'nivel': 'error', 'texto': 'Estás grabando de lado.'},
          ],
        },
      });
      expect(g.fallida, isTrue);
      expect(g.enProceso, isFalse);
      expect(g.storageVideoPath, 'u/videos/abc.mp4');
      expect(g.tituloProcesado, 'No pudimos usar este video.');
      expect(g.mensajes.single.codigo, 'ANGULO_LATERAL');
      expect(g.mensajes.single.nivel, 'error');
      expect(g.procesadoEn?.year, 2026);
      expect(g.copyWith(nombre: 'OTRA').mensajes.single.texto, 'Estás grabando de lado.');
    });

    test('estados del procesador', () {
      GlosaUsuario con(String e) => GlosaUsuario(id: 'x', usuarioId: 'u', nombre: 'A', estado: e);
      expect(con('pendiente').enProceso, isTrue);
      expect(con('procesando').enProceso, isTrue);
      expect(con('listo').enProceso, isFalse);
      expect(con('error').fallida, isTrue);
      expect(con('listo').fallida, isFalse);
    });

    test('tolera mensajes nulos o con otra forma', () {
      expect(GlosaUsuario.fromJson({'id': 1, 'mensajes': null}).mensajes, isEmpty);
      expect(GlosaUsuario.fromJson({'id': 1, 'mensajes': 'texto'}).mensajes, isEmpty);
      expect(GlosaUsuario.fromJson({'id': 1, 'mensajes': {'titulo': 'T'}}).tituloProcesado, 'T');
    });

    test('ruta del video: UID primero, en la carpeta videos', () {
      expect(GlosaUsuario.rutaVideoPara('uid-1', 'abc'), 'uid-1/videos/abc.mp4');
      final j = GlosaUsuario(
        id: '', usuarioId: 'u', nombre: 'A', estado: 'pendiente',
        storagePath: 'u/glosas/A.json', storageVideoPath: 'u/videos/abc.mp4',
      ).toInsertJson();
      expect(j['storage_video_path'], 'u/videos/abc.mp4');
      expect(j.containsKey('mensajes'), isFalse);
    });

    test('toInsertJson no envía id ni fechas', () {
      final j = GlosaUsuario(
        id: 'x',
        usuarioId: 'u',
        nombre: 'A',
        estado: 'listo',
        creadoEn: DateTime.utc(2026),
      ).toInsertJson();
      expect(j.containsKey('id'), isFalse);
      expect(j.containsKey('creado_en'), isFalse);
      expect(j['usuario_id'], 'u');
    });
  });
}
