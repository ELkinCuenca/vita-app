import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:vita_app/services/corpus_service.dart';

List<int> _gz(String s) => gzip.encode(utf8.encode(s));
String _hash16(List<int> b) => sha256.convert(b).toString().substring(0, 16);

/// Bucket del corpus en memoria, con el mismo índice que genera
/// vita_pipeline/generar_indice_corpus.py.
class _BucketFalso {
  final objetos = <String, List<int>>{};
  final pedidos = <String>[];
  var sinRed = false;
  var demora = Duration.zero;
  var _enVuelo = 0;
  var maxEnVuelo = 0;

  void glosa(String nombre, [String? json]) =>
      objetos['$nombre.json.gz'] = _gz(json ?? '{"metadata":{"glosa":"$nombre"}}');

  void publicarIndice({int formato = 1}) {
    final glosas = <String, List<Map<String, dynamic>>>{};
    for (final e in objetos.entries) {
      if (e.key == CorpusService.nombreIndice) continue;
      final base = IndiceCorpus.claveBase(e.key.replaceAll('.json.gz', ''));
      (glosas[base] ??= []).add(
          {'f': e.key, 'h': _hash16(e.value), 'b': e.value.length});
    }
    objetos[CorpusService.nombreIndice] = _gz(jsonEncode({
      'formato': formato,
      'generado': '2026-09-23T15:00:00+00:00',
      'glosas': glosas,
    }));
  }

  int pedidosDe(String objeto) => pedidos.where((p) => p == objeto).length;

  /// Publica una versión con formato 2 en `{version}/` y su `_actual.json`.
  /// Los objetos siguen en la raíz (`p: ""`), como v5_7_7; con [prefijo]
  /// se citan desde esa carpeta.
  void publicarVersion(String version,
      {String appMin = '1.0.0', String prefijo = '', bool shaCorrecto = true}) {
    final glosas = <String, List<Map<String, dynamic>>>{};
    for (final e in objetos.entries.toList()) {
      if (!e.key.endsWith('.json.gz') || e.key.contains('/') || e.key == CorpusService.nombreIndice) {
        continue;
      }
      final base = IndiceCorpus.claveBase(e.key.replaceAll('.json.gz', ''));
      (glosas[base] ??= []).add({
        'f': e.key, 'h': _hash16(e.value), 'b': e.value.length,
        'q': 'ALTA', 'fr': 40, 'p': prefijo,
      });
      if (prefijo.isNotEmpty) objetos['$prefijo/${e.key}'] = e.value;
    }
    final indice = _gz(jsonEncode({
      'formato': 2, 'version': version, 'generado': '2026-10-10T05:00:00+00:00',
      'archivos': glosas.values.fold<int>(0, (t, l) => t + l.length), 'glosas': glosas,
    }));
    objetos['$version/${CorpusService.nombreIndice}'] = indice;
    objetos[CorpusService.nombreActual] = utf8.encode(jsonEncode({
      'version': version,
      'indice': '$version/${CorpusService.nombreIndice}',
      'app_min': appMin,
      'sha256_indice': shaCorrecto ? sha256.convert(indice).toString() : '0' * 64,
    }));
  }

  http.Client cliente() => MockClient((req) async {
        // Ruta dentro del bucket: lo que sigue a ".../bucket-de-prueba/".
        final segs = req.url.pathSegments;
        final objeto = segs.sublist(segs.indexOf('bucket-de-prueba') + 1).join('/');
        pedidos.add(objeto);
        if (sinRed) throw const SocketException('sin red');
        _enVuelo++;
        maxEnVuelo = max(maxEnVuelo, _enVuelo);
        try {
          if (demora > Duration.zero) await Future.delayed(demora);
          final b = objetos[objeto];
          return b == null
              ? http.Response('not found', 404)
              : http.Response.bytes(b, 200);
        } finally {
          _enVuelo--;
        }
      });
}

void main() {
  late Directory dir;
  late _BucketFalso bucket;

  // Cada lectura del reloj avanza un minuto: el orden del LRU es exacto.
  var instante = DateTime(2026, 9, 23);
  DateTime reloj() => instante = instante.add(const Duration(minutes: 1));

  CorpusService servicio({int maxArchivos = 200, int concurrencia = 4}) =>
      CorpusService(
        client: bucket.cliente(),
        urlBase: Uri.parse(
            'https://falso.test/storage/v1/object/public/bucket-de-prueba/'),
        directorio: () async => dir,
        reloj: reloj,
        maxArchivos: maxArchivos,
        concurrencia: concurrencia,
      );

  Future<List<String>> enCache() async {
    final glosas = Directory('${dir.path}${Platform.pathSeparator}glosas');
    if (!await glosas.exists()) return [];
    return [
      await for (final e in glosas.list())
        if (e.path.endsWith('.json.gz'))
          e.uri.pathSegments.last.split('.').first,
    ]..sort();
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('vita_corpus_test_');
    bucket = _BucketFalso();
  });

  tearDown(() => dir.deleteSync(recursive: true));

  group('IndiceCorpus.claveBase replica la normalización de Unity', () {
    test('mayúsculas, guiones, espacios y variantes', () {
      expect(IndiceCorpus.claveBase('banco'), 'BANCO');
      expect(IndiceCorpus.claveBase('BETUN_VAR02'), 'BETUN');
      expect(IndiceCorpus.claveBase(' cuenta-corriente  '), 'CUENTA_CORRIENTE');
      expect(IndiceCorpus.claveBase('a  b'), 'A_B');
      expect(IndiceCorpus.claveBase('__MAS__'), 'MAS');
    });

    test('solo quita el sufijo _VARnn final', () {
      expect(IndiceCorpus.claveBase('VARIOS'), 'VARIOS');
      expect(IndiceCorpus.claveBase('X_VAR02_Y'), 'X_VAR02_Y');
    });
  });

  group('Índice', () {
    test('se descarga de la red y queda copia en disco', () async {
      bucket
        ..glosa('BANCO')
        ..glosa('BANCO_VAR02')
        ..publicarIndice();

      final s = servicio();
      final indice = await s.revalidarIndice();

      expect(s.origenIndice, OrigenIndice.red);
      expect(indice.totalArchivos, 2);
      expect(indice.generado, DateTime.utc(2026, 9, 23, 15));
      expect(File('${dir.path}/${CorpusService.nombreIndice}').existsSync(),
          isTrue);
    });

    test('sin red usa la copia en disco', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      await servicio().revalidarIndice();

      bucket.sinRed = true;
      final s = servicio();
      final indice = await s.revalidarIndice();

      expect(s.origenIndice, OrigenIndice.disco);
      expect(indice.archivosDe('BANCO'), hasLength(1));
    });

    test('sin red ni copia en disco falla con un mensaje claro', () async {
      bucket.sinRed = true;
      expect(
        servicio().revalidarIndice(),
        throwsA(isA<CorpusFailure>()
            .having((e) => e.mensaje, 'mensaje', contains('sin conexión'))),
      );
    });

    test('una respuesta ilegible no pisa la copia buena del disco', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      await servicio().revalidarIndice();

      bucket.objetos[CorpusService.nombreIndice] = utf8.encode('<html>');
      final s = servicio();
      final indice = await s.revalidarIndice();
      expect(s.origenIndice, OrigenIndice.disco);
      expect(indice.archivosDe('BANCO'), isNotNull);

      bucket.sinRed = true;
      expect((await servicio().revalidarIndice()).archivosDe('BANCO'),
          isNotNull);
    });

    test('un formato desconocido pide actualizar la app', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice(formato: 3);
      expect(
        servicio().revalidarIndice(),
        throwsA(isA<CorpusFailure>()
            .having((e) => e.mensaje, 'mensaje', contains('Actualiza'))),
      );
    });

    test('obtenerIndice reutiliza el de memoria', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      final s = servicio();
      await s.revalidarIndice();
      await s.obtenerIndice();
      await s.obtenerIndice();

      expect(bucket.pedidosDe(CorpusService.nombreIndice), 1);
    });
  });

  group('Índice según _actual.json y app_min', () {
    CorpusService servicioVersion(String version) => CorpusService(
          client: bucket.cliente(),
          urlBase: Uri.parse('https://falso.test/storage/v1/object/public/bucket-de-prueba/'),
          directorio: () async => dir,
          reloj: reloj,
          versionApp: version,
        );

    test('sin _actual.json usa el índice de la raíz (formato 1)', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      final i = await servicio().revalidarIndice();
      expect(i.formato, 1);
      expect(i.etiqueta, 'raiz');
      expect(bucket.pedidosDe(CorpusService.nombreActual), 1);
    });

    test('una app más vieja que app_min sigue con la raíz', () async {
      bucket
        ..glosa('ANO')
        ..publicarIndice()
        ..publicarVersion('v5_7_7', appMin: '1.1.0');
      final i = await servicioVersion('1.0.0').revalidarIndice();
      expect(i.formato, 1);
      expect(bucket.pedidosDe('v5_7_7/${CorpusService.nombreIndice}'), 0);
    });

    test('si cumple app_min lee el formato 2 de la versión publicada', () async {
      bucket
        ..glosa('BANYO')
        ..glosa('BANYO_VAR02')
        ..publicarIndice()
        ..publicarVersion('v5_7_7', appMin: '1.1.0');
      final i = await servicioVersion('1.1.0').revalidarIndice();
      expect(i.formato, 2);
      expect(i.etiqueta, 'v5_7_7');
      final a = i.archivosDe('BANYO')!;
      expect(a.map((x) => x.objeto), containsAll(['BANYO.json.gz', 'BANYO_VAR02.json.gz']));
      expect(a.first.calidad, 'ALTA');
      expect(a.first.frames, 40);
      expect(a.first.rutaEnBucket, a.first.objeto); // p == "": en la raíz
    });

    test('con prefijo p los archivos se descargan desde la carpeta de la versión', () async {
      bucket
        ..glosa('HOLA')
        ..publicarVersion('v5_7_8', prefijo: 'v5_7_8');
      final s = servicioVersion('1.0.0');
      final archivo = (await s.revalidarIndice()).archivosDe('HOLA')!.single;
      expect(archivo.rutaEnBucket, 'v5_7_8/HOLA.json.gz');
      final local = await s.obtenerArchivo(archivo);
      expect(local.deCache, isFalse);
      expect(bucket.pedidosDe('v5_7_8/HOLA.json.gz'), 1);
      expect(bucket.pedidosDe('HOLA.json.gz'), 0);
    });

    test('sha256_indice no coincide y no hay copia: usa el índice de la raíz', () async {
      bucket
        ..glosa('HOLA')
        ..publicarIndice()
        ..publicarVersion('v5_7_7', shaCorrecto: false);
      final i = await servicioVersion('1.0.0').revalidarIndice();
      expect(i.etiqueta, 'raiz');
      expect(i.archivosDe('HOLA'), isNotNull);
      // La copia en disco es la de la raíz, no la que no coincidía.
      bucket.sinRed = true;
      expect((await servicioVersion('1.0.0').revalidarIndice()).etiqueta, 'raiz');
    });

    test('sha256_indice no coincide: prefiere la última copia válida en disco', () async {
      bucket
        ..glosa('HOLA')
        ..publicarIndice()
        ..publicarVersion('v5_7_7');
      expect((await servicioVersion('1.0.0').revalidarIndice()).etiqueta, 'v5_7_7');
      bucket.publicarVersion('v5_7_7', shaCorrecto: false);
      final i = await servicioVersion('1.0.0').revalidarIndice();
      expect(i.etiqueta, 'v5_7_7');
      expect(i.archivosDe('HOLA'), isNotNull);
    });

    test('sin red usa la última copia en disco, sea del formato que sea', () async {
      bucket
        ..glosa('HOLA')
        ..publicarVersion('v5_7_7');
      await servicioVersion('1.0.0').revalidarIndice();
      bucket.sinRed = true;
      final i = await servicioVersion('1.0.0').revalidarIndice();
      expect(i.etiqueta, 'v5_7_7');
    });

    test('compararVersiones', () {
      expect(CorpusService.compararVersiones('1.0.0', '1.1.0'), lessThan(0));
      expect(CorpusService.compararVersiones('1.1.0+3', '1.1.0'), 0);
      expect(CorpusService.compararVersiones('1.10.0', '1.9.9'), greaterThan(0));
      expect(CorpusService.compararVersiones('2', '1.9'), greaterThan(0));
    });

    test('versionAppPorDefecto coincide con pubspec.yaml', () {
      final linea = File('pubspec.yaml')
          .readAsLinesSync()
          .firstWhere((l) => l.startsWith('version:'));
      final version = linea.split(':')[1].trim().split('+').first;
      expect(CorpusService.versionAppPorDefecto, version);
    });
  });

  group('planificar', () {
    test('resuelve variantes, omite letras y reporta ausentes', () async {
      bucket
        ..glosa('BANCO')
        ..glosa('BANCO_VAR02')
        ..glosa('ABOGADO_VAR02')
        ..publicarIndice();
      final s = servicio();
      final indice = await s.revalidarIndice();

      final plan = s.planificar(
        indice,
        ['banco', 'LETRA:A', 'ABOGADO', 'XYZ', 'BANCO_VAR02', ' ', 'letra:b'],
      );

      expect(plan.archivos.map((a) => a.nombre),
          ['BANCO', 'BANCO_VAR02', 'ABOGADO_VAR02']);
      expect(plan.noEncontradas, ['XYZ']);
      expect(plan.bytesTotales,
          plan.archivos.fold<int>(0, (t, a) => t + a.bytes));
    });
  });

  group('Descarga y caché', () {
    test('la primera vez descarga y la segunda sale de la caché', () async {
      const json = '{"metadata":{"glosa":"BANCO","t":"12:30"}}';
      bucket
        ..glosa('BANCO', json)
        ..publicarIndice();
      final s = servicio();
      final archivo = (await s.revalidarIndice()).archivosDe('BANCO')!.single;

      final primera = await s.obtenerArchivo(archivo);
      final segunda = await s.obtenerArchivo(archivo);

      expect(primera.deCache, isFalse);
      expect(segunda.deCache, isTrue);
      expect(segunda.ruta, primera.ruta);
      expect(bucket.pedidosDe('BANCO.json.gz'), 1);
      expect(await CorpusService.descomprimir(segunda.ruta), json);
    });

    test('un contenido que no coincide con el hash no entra en caché',
        () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      final s = servicio();
      final archivo = (await s.revalidarIndice()).archivosDe('BANCO')!.single;

      bucket.glosa('BANCO', '{"otro":"contenido"}');

      await expectLater(
        s.obtenerArchivo(archivo),
        throwsA(isA<CorpusFailure>()
            .having((e) => e.mensaje, 'mensaje', contains('no coincide'))),
      );
      expect(await enCache(), isEmpty);
    });

    test('un 404 se reporta como ausente del corpus en línea', () async {
      bucket
        ..glosa('BANCO')
        ..publicarIndice();
      final s = servicio();
      final archivo = (await s.revalidarIndice()).archivosDe('BANCO')!.single;
      bucket.objetos.remove('BANCO.json.gz');

      expect(
        s.obtenerArchivo(archivo),
        throwsA(isA<CorpusFailure>()
            .having((e) => e.mensaje, 'mensaje', contains('no está'))),
      );
    });

    test('una glosa re-puntuada se descarga de nuevo y borra la vieja',
        () async {
      bucket
        ..glosa('BANCO', '{"v":1}')
        ..publicarIndice();
      final s = servicio();
      await s.obtenerArchivo((await s.revalidarIndice()).archivosDe('BANCO')!.single);

      bucket
        ..glosa('BANCO', '{"v":2}')
        ..publicarIndice();
      final nueva = (await s.revalidarIndice()).archivosDe('BANCO')!.single;
      final local = await s.obtenerArchivo(nueva);

      expect(local.deCache, isFalse);
      expect(await CorpusService.descomprimir(local.ruta), '{"v":2}');
      expect(await enCache(), ['BANCO']);
    });

    test('un fallo no detiene al resto del lote', () async {
      for (final g in ['A', 'B', 'C']) {
        bucket.glosa(g);
      }
      bucket.publicarIndice();
      final s = servicio();
      final indice = await s.revalidarIndice();
      final archivos = s.planificar(indice, ['A', 'B', 'C']).archivos;
      bucket.objetos.remove('B.json.gz');

      final r = await s.obtenerArchivos(archivos);

      expect(r.listos.map((l) => l.archivo.nombre), ['A', 'C']);
      expect(r.fallos.keys.map((a) => a.nombre), ['B']);
    });

    test('nunca hay más descargas simultáneas que la concurrencia', () async {
      final nombres = [for (var i = 0; i < 10; i++) 'G$i'];
      for (final g in nombres) {
        bucket.glosa(g);
      }
      bucket
        ..publicarIndice()
        ..demora = const Duration(milliseconds: 20);
      final s = servicio(concurrencia: 4);
      final indice = await s.revalidarIndice();

      final r =
          await s.obtenerArchivos(s.planificar(indice, nombres).archivos);

      expect(r.listos, hasLength(10));
      expect(bucket.maxEnVuelo, 4);
    });
  });

  group('LRU', () {
    test('desaloja el menos usado, y usar uno lo rejuvenece', () async {
      for (final g in ['A', 'B', 'C', 'D']) {
        bucket.glosa(g);
      }
      bucket.publicarIndice();
      final s = servicio(maxArchivos: 3);
      final indice = await s.revalidarIndice();
      ArchivoCorpus de(String g) => indice.archivosDe(g)!.single;

      await s.obtenerArchivo(de('A'));
      await s.obtenerArchivo(de('B'));
      await s.obtenerArchivo(de('C'));
      await s.obtenerArchivo(de('A')); // acierto: A pasa a ser el más reciente
      await s.obtenerArchivo(de('D'));

      expect(await enCache(), ['A', 'C', 'D']);
    });

    // El orden sale de lastModified, que el servicio fija en cada uso. No
    // depende de atime, que en Android no es fiable (noatime/relatime).
    test('un HIT actualiza lastModified y cambia el orden de desalojo',
        () async {
      for (final g in ['A', 'B', 'C']) {
        bucket.glosa(g);
      }
      bucket.publicarIndice();
      final s = servicio(maxArchivos: 2);
      final indice = await s.revalidarIndice();
      ArchivoCorpus de(String g) => indice.archivosDe(g)!.single;
      DateTime fecha(ArchivoLocal l) => File(l.ruta).lastModifiedSync();

      final a = await s.obtenerArchivo(de('A'));
      final b = await s.obtenerArchivo(de('B'));
      final aAntes = fecha(a);
      expect(aAntes.isBefore(fecha(b)), isTrue,
          reason: 'sin el HIT, A es el más antiguo');

      final hit = await s.obtenerArchivo(de('A'));
      expect(hit.deCache, isTrue);
      expect(fecha(hit).isAfter(aAntes), isTrue,
          reason: 'el HIT tiene que mover la fecha de A');
      expect(fecha(hit).isAfter(fecha(b)), isTrue,
          reason: 'tras el HIT, A es más reciente que B');

      await s.obtenerArchivo(de('C'));
      expect(await enCache(), ['A', 'C'],
          reason: 'sale B, no A: el HIT cambió el orden');
    });

    test('no desaloja archivos del lote en curso', () async {
      for (final g in ['A', 'B', 'C', 'D']) {
        bucket.glosa(g);
      }
      bucket.publicarIndice();
      final s = servicio(maxArchivos: 2, concurrencia: 1);
      final indice = await s.revalidarIndice();

      await s.obtenerArchivos(s.planificar(indice, ['A', 'B', 'C']).archivos);
      expect(await enCache(), ['A', 'B', 'C']);

      await s.obtenerArchivo(indice.archivosDe('D')!.single);
      expect(await enCache(), ['C', 'D']);
    });

    test('vaciarCache borra las glosas y conserva el índice', () async {
      bucket
        ..glosa('A')
        ..glosa('B')
        ..publicarIndice();
      final s = servicio();
      final indice = await s.revalidarIndice();
      await s.obtenerArchivos(s.planificar(indice, ['A', 'B']).archivos);

      final antes = await s.tamanoCache();
      expect(antes.archivos, 2);
      expect(antes.bytes,
          bucket.objetos['A.json.gz']!.length + bucket.objetos['B.json.gz']!.length);

      await s.vaciarCache();
      expect((await s.tamanoCache()).archivos, 0);

      bucket.sinRed = true;
      expect((await servicio().revalidarIndice()).archivosDe('A'), isNotNull);
    });
  });

  group('descomprimir', () {
    test('un archivo dañado da un error claro', () async {
      final f = File('${dir.path}/roto.json.gz')..writeAsStringSync('no-gzip');
      expect(CorpusService.descomprimir(f.path),
          throwsA(isA<CorpusFailure>()));
    });

    test('un archivo inexistente da un error claro', () async {
      expect(CorpusService.descomprimir('${dir.path}/nada.json.gz'),
          throwsA(isA<CorpusFailure>()));
    });
  });
}
