import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:vita_app/models/glosa_usuario.dart';
import 'package:vita_app/services/cache_personales.dart';
import 'package:vita_app/services/corpus_service.dart';
import 'package:vita_app/services/glosas_asset.dart';
import 'package:vita_app/services/glosas_personales.dart';
import 'package:vita_app/services/resolvedor_glosas.dart';

class _CorpusFalso extends CorpusService {
  _CorpusFalso(this.indiceFalso) : super(concurrencia: 2);

  IndiceCorpus? indiceFalso;
  final Set<String> enCache = {};
  final Set<String> fallan = {};
  final Map<String, Duration> demoras = {};
  final List<String> pedidos = [];

  @override
  Future<IndiceCorpus> obtenerIndice() async {
    final i = indiceFalso;
    if (i == null) throw const CorpusFailure('Índice del corpus: sin conexión.');
    return i;
  }

  @override
  Future<ArchivoLocal> obtenerArchivo(ArchivoCorpus archivo,
      {Set<String> protegidos = const {}}) async {
    pedidos.add(archivo.objeto);
    final d = demoras[archivo.objeto] ?? Duration.zero;
    if (d > Duration.zero) await Future.delayed(d);
    if (fallan.contains(archivo.objeto)) {
      throw CorpusFailure('${archivo.nombre}: HTTP 500.');
    }
    final cache = enCache.contains(archivo.objeto);
    return ArchivoLocal(
      archivo: archivo,
      ruta: '/cache/glosas/${archivo.nombre}.${archivo.hash}.json.gz',
      deCache: cache,
      duracion: Duration(milliseconds: cache ? 3 : 120),
    );
  }
}

class _PersonalesFalsas implements FuentePersonales {
  _PersonalesFalsas(List<String> nombres)
      : glosas = [
          for (final n in nombres)
            GlosaUsuario(id: 'id_$n', usuarioId: 'u1', nombre: n, estado: GlosaUsuario.estadoListo),
        ];

  final List<GlosaUsuario> glosas;
  final Set<String> enCache = {};
  final Set<String> fallan = {};
  Duration demora = Duration.zero;
  final List<String> pedidos = [];

  static String claveDe(String nombre) => '${nombre}_UABCD1234';

  @override
  Future<IndicePersonal?> indice() async => IndicePersonal(glosas);

  @override
  Future<PersonalLocal> obtener(GlosaUsuario g) async {
    pedidos.add(g.nombre);
    if (demora > Duration.zero) await Future.delayed(demora);
    if (fallan.contains(g.nombre)) throw PersonalFailure('${g.nombre}: sin conexión.');
    final cache = enCache.contains(g.nombre);
    return PersonalLocal(
      glosa: g,
      clave: claveDe(g.nombre),
      ruta: '/cache/personales/${g.id}.json.gz',
      bytes: 700,
      deCache: cache,
      duracion: Duration(milliseconds: cache ? 2 : 90),
    );
  }
}

class _AssetsFalsos implements FuenteAssets {
  bool falla = false;
  int pedidos = 0;
  String hash = 'aaaa111122223333';

  @override
  bool contiene(String base) => base == 'PAUSA_DELETREO';

  @override
  Future<AssetLocal> obtener(String base) async {
    pedidos++;
    if (falla) throw const FileSystemException('asset dañado');
    return AssetLocal(
      nombre: base,
      hash: hash,
      ruta: '/cache/assets/$base.$hash.json.gz',
      bytes: 2800,
      deCache: pedidos > 1,
      duracion: const Duration(milliseconds: 4),
    );
  }
}

IndiceCorpus _indice(Map<String, List<String>> glosas) => IndiceCorpus.fromJson({
      'formato': 1,
      'glosas': {
        for (final e in glosas.entries)
          e.key: [
            for (final f in e.value) {'f': '$f.json.gz', 'h': 'h_$f', 'b': 1000},
          ],
      },
    });

void main() {
  late _CorpusFalso corpus;
  late List<String> escritas;
  var ahora = DateTime.utc(2026, 10, 13, 12);

  /// [resources]: glosas base del APK; null = la app no tiene la lista.
  ResolvedorGlosas resolvedor({
    Duration limite = const Duration(seconds: 8),
    Set<String>? resources = const {'BANCO', 'HOLA'},
    FuentePersonales? personales,
    FuenteAssets? assets,
  }) =>
      ResolvedorGlosas(
        corpus: corpus,
        personales: personales,
        assets: assets,
        limite: limite,
        escritor: (l) async => escritas.addAll(l),
        resources: () async => resources,
        reloj: () => ahora,
      );

  /// Lo que Unity devuelve al registrar un `VITA_GLOSA_GZ`.
  void confirmar(ResolvedorGlosas res, String archivo, {int gunzip = 1, int parse = 2}) =>
      res.mensajeUnity('[VITA-TIMING] GZ $archivo base=${IndiceCorpus.claveBase(archivo)} '
          'gunzip=${gunzip}ms parse=${parse}ms');

  setUp(() {
    corpus = _CorpusFalso(_indice({
      'BANCO': ['BANCO_VAR02', 'BANCO'],
      'HOLA': ['HOLA'],
    }));
    escritas = [];
  });

  test('corpus en línea: entrega todas las variantes, base primero; omite letras', () async {
    final r = await resolvedor().resolver(['BANCO', 'LETRA:A', 'IR', 'BANCO']);
    expect(r.envios.map((e) => e.nombre), ['BANCO', 'BANCO_VAR02']);
    expect(r.envios.first.mensaje,
        'VITA_GLOSA_GZ:BANCO:/cache/glosas/BANCO.h_BANCO.json.gz');
    expect(r.registros.map((x) => '${x.glosa}:${x.origen.name}:${x.motivo}'),
        ['BANCO:red:', 'IR:resources:no_en_indice;sin_resources']);
    expect(r.registros.first.archivos, 2);
    expect(r.registros.first.descargaMs, 120);
    expect(r.tiempoAgotado, isFalse);
  });

  test('todo en caché: origen cache', () async {
    corpus.enCache.addAll(['HOLA.json.gz']);
    final r = await resolvedor().resolver(['HOLA']);
    expect(r.registros.single.origen, OrigenGlosa.cache);
    expect(r.envios.single.nombre, 'HOLA');
  });

  test('lo que Unity ya tiene no se reenvía ni se descarga; tras UNITY_READY sí', () async {
    final res = resolvedor();
    await res.resolver(['HOLA']);
    confirmar(res, 'HOLA');
    corpus.pedidos.clear();

    final segunda = await res.resolver(['HOLA']);
    expect(segunda.envios, isEmpty);
    expect(segunda.registros.single.origen, OrigenGlosa.unity);
    expect(corpus.pedidos, isEmpty);

    res.mensajeUnity('UNITY_READY');
    final tercera = await res.resolver(['HOLA']);
    expect(tercera.envios.single.nombre, 'HOLA');
  });

  test('un hash nuevo en el índice se vuelve a entregar', () async {
    final res = resolvedor();
    await res.resolver(['HOLA']);
    confirmar(res, 'HOLA');
    corpus.indiceFalso = IndiceCorpus.fromJson({
      'formato': 1,
      'glosas': {
        'HOLA': [{'f': 'HOLA.json.gz', 'h': 'h_nuevo', 'b': 900}],
      },
    });
    final r = await res.resolver(['HOLA']);
    expect(r.envios.single.clave, 'HOLA.json.gz|h_nuevo');
  });

  test('tope de tiempo: lo que no llega pasa a Resources sin bloquear', () async {
    corpus.demoras['BANCO_VAR02.json.gz'] = const Duration(milliseconds: 300);
    final r = await resolvedor(limite: const Duration(milliseconds: 60)).resolver(['HOLA', 'BANCO']);
    expect(r.tiempoAgotado, isTrue);
    expect(r.registros.map((x) => '${x.glosa}:${x.origen.name}:${x.motivo}'),
        ['HOLA:red:', 'BANCO:resources:tiempo_agotado']);
    // BANCO está en Resources: no se entrega ninguna variante y Unity la completa de allí.
    expect(r.envios.map((e) => e.nombre), ['HOLA']);
  });

  test('glosa que no está en Resources: se entregan las variantes que llegaron', () async {
    corpus.demoras['BANCO_VAR02.json.gz'] = const Duration(milliseconds: 300);
    final r = await resolvedor(limite: const Duration(milliseconds: 60), resources: {'HOLA'})
        .resolver(['BANCO']);
    expect(r.envios.map((e) => e.nombre), ['BANCO']);
    expect(r.registros.single.origen, OrigenGlosa.red);
    expect(r.registros.single.motivo, 'parcial 1/2: tiempo_agotado');
  });

  test('sin la lista de Resources: todo o nada', () async {
    corpus.demoras['BANCO_VAR02.json.gz'] = const Duration(milliseconds: 300);
    final r = await resolvedor(limite: const Duration(milliseconds: 60), resources: null)
        .resolver(['BANCO']);
    expect(r.envios, isEmpty);
    expect(r.registros.single.motivo, 'tiempo_agotado');
  });

  test('si falla una variante, la glosa entera sale de Resources', () async {
    corpus.fallan.add('BANCO_VAR02.json.gz');
    final r = await resolvedor().resolver(['BANCO']);
    expect(r.envios, isEmpty);
    expect(r.registros.single.origen, OrigenGlosa.resources);
    expect(r.registros.single.motivo, contains('HTTP 500'));
  });

  test('si no llega ninguna variante y no está en Resources, queda marcado', () async {
    corpus.fallan.addAll(['BANCO.json.gz', 'BANCO_VAR02.json.gz']);
    final r = await resolvedor(resources: {'HOLA'}).resolver(['BANCO']);
    expect(r.envios, isEmpty);
    expect(r.registros.single.motivo, endsWith(';sin_resources'));
  });

  test('sin índice: todo de Resources', () async {
    corpus.indiceFalso = null;
    final r = await resolvedor().resolver(['HOLA', 'BANCO']);
    expect(r.envios, isEmpty);
    expect(r.registros.every((x) => x.motivo == 'sin_indice'), isTrue);
  });

  test('tiempos de Unity y CSV al terminar la animación', () async {
    final res = resolvedor();
    await res.resolver(['BANCO', 'HOLA']);
    res.marcarEnvio();
    res.mensajeUnity('[VITA-TIMING] GZ BANCO base=BANCO gunzip=10ms parse=30ms chars=5');
    res.mensajeUnity('[VITA-TIMING] GZ BANCO_VAR02 base=BANCO gunzip=5ms parse=20ms chars=5');
    confirmar(res, 'HOLA');
    ahora = ahora.add(const Duration(milliseconds: 250));
    res.mensajeUnity('VITA_GLOSA_START:BANCO');
    ahora = ahora.add(const Duration(milliseconds: 900));
    res.mensajeUnity('VITA_GLOSA_START:HOLA');
    expect(escritas, isEmpty);

    res.mensajeUnity('VITA_ANIMATION_DONE');
    await Future<void>.delayed(Duration.zero);
    expect(escritas, hasLength(2));
    final banco = escritas.first.split(',');
    final cols = RegistroGlosa.cabeceraCsv.split(',');
    expect(banco, hasLength(cols.length));
    String col(List<String> fila, String nombre) => fila[cols.indexOf(nombre)];
    expect(col(banco, 'glosa'), 'BANCO');
    expect(col(banco, 'origen'), 'red');
    expect(col(banco, 'indice'), 'raiz');
    expect(col(banco, 'gunzip_ms'), '15');
    expect(col(banco, 'parse_ms'), '50');
    expect(col(banco, 'hasta_inicio_ms'), '250');
    expect(col(escritas.last.split(','), 'hasta_inicio_ms'), '1150');
  });

  test('sin [VITA-TIMING] GZ antes del fin: sin_confirmar, y se vuelve a entregar', () async {
    final res = resolvedor();
    await res.resolver(['BANCO', 'HOLA']);
    res.marcarEnvio();
    confirmar(res, 'BANCO');
    res.mensajeUnity('VITA_ANIMATION_DONE');
    await Future<void>.delayed(Duration.zero);
    final cols = RegistroGlosa.cabeceraCsv.split(',');
    String col(String linea, String nombre) => linea.split(',')[cols.indexOf(nombre)];
    expect(escritas.map((l) => '${col(l, 'glosa')}:${col(l, 'origen')}:${col(l, 'motivo')}'), [
      'BANCO:sin_confirmar:previsto=red gz=1/2',
      'HOLA:sin_confirmar:previsto=red gz=0/1',
    ]);

    // Nada quedó registrado como "en Unity": la frase siguiente lo entrega otra vez.
    final r = await res.resolver(['HOLA']);
    expect(r.envios.map((e) => e.nombre), ['HOLA']);
  });

  test('traza GZ con base=- (no registrada) no confirma; VITA_ERROR:GZ va al motivo', () async {
    final res = resolvedor();
    await res.resolver(['BANCO', 'HOLA']);
    res.mensajeUnity('[VITA-TIMING] GZ BANCO base=- gunzip=1ms parse=2ms chars=5');
    confirmar(res, 'BANCO_VAR02');
    res.mensajeUnity('VITA_ERROR:GZ:HOLA:gzip:InvalidDataException');
    res.mensajeUnity('VITA_ANIMATION_DONE');
    await Future<void>.delayed(Duration.zero);
    final cols = RegistroGlosa.cabeceraCsv.split(',');
    String col(String linea, String nombre) => linea.split(',')[cols.indexOf(nombre)];
    expect(escritas.map((l) => '${col(l, 'glosa')}:${col(l, 'origen')}:${col(l, 'motivo')}'), [
      'BANCO:sin_confirmar:gz_sin_registro:BANCO;previsto=red gz=1/2',
      'HOLA:sin_confirmar:gz_error:HOLA:gzip:InvalidDataException;previsto=red gz=0/1',
    ]);
    // Solo BANCO_VAR02 quedó en Unity: BANCO y HOLA se vuelven a entregar.
    final r = await res.resolver(['BANCO', 'HOLA']);
    expect(r.envios.map((e) => e.nombre), ['BANCO', 'HOLA']);
  });

  test('una frase nueva vuelca la anterior aunque no haya terminado', () async {
    final res = resolvedor();
    await res.resolver(['HOLA']);
    await res.resolver(['BANCO']);
    expect(escritas, hasLength(1));
    expect(escritas.single, contains(',HOLA,'));
  });

  test('aCsv escapa comas y comillas', () {
    final r = RegistroGlosa(frase: 1, glosa: 'X', origen: OrigenGlosa.resources, indice: 'raiz')
      ..motivo = 'X: fallo, "raro"';
    expect(r.aCsv(DateTime.utc(2026)), contains('"X: fallo, ""raro"""'));
  });

  group('glosas personales (primer nivel)', () {
    String fila(String linea, String nombre) =>
        linea.split(',')[RegistroGlosa.cabeceraCsv.split(',').indexOf(nombre)];

    test('la personal va primero, con su clave en los tokens; el resto sigue al corpus', () async {
      final mias = _PersonalesFalsas(['BANCO']);
      final r = await resolvedor(personales: mias).resolver(['BANCO', 'LETRA:A', 'HOLA', 'BANCO']);
      expect(r.envios.map((e) => e.nombre), ['BANCO_UABCD1234', 'HOLA']);
      expect(r.envios.first.mensaje,
          'VITA_GLOSA_GZ:BANCO_UABCD1234:/cache/personales/id_BANCO.json.gz');
      expect(r.tokens, ['BANCO_UABCD1234', 'LETRA:A', 'HOLA', 'BANCO_UABCD1234']);
      expect(r.claves, {'BANCO_UABCD1234': 'BANCO'});
      expect(r.registros.map((x) => '${x.glosa}:${x.origen.csv}:${x.motivo}:${x.indice}'),
          ['BANCO:personal:red:personal', 'HOLA:red::raiz']);
      expect(corpus.pedidos, ['HOLA.json.gz']); // de BANCO no se pide nada al corpus
    });

    test('con "Usar mis señas" apagado no se consultan', () async {
      final mias = _PersonalesFalsas(['BANCO']);
      final r = await resolvedor(personales: mias).resolver(['BANCO'], usarPersonales: false);
      expect(mias.pedidos, isEmpty);
      expect(r.tokens, ['BANCO']);
      expect(r.registros.single.origen, OrigenGlosa.red);
    });

    test('equivalencia N/NY: el token ANO usa la personal ANYO', () async {
      final r = await resolvedor(personales: _PersonalesFalsas(['ANYO'])).resolver(['ANO']);
      expect(r.tokens, ['ANYO_UABCD1234']);
      expect(r.claves, {'ANYO_UABCD1234': 'ANO'});
      expect(r.registros.single.motivo, 'red;nombre=ANYO');
    });

    test('si la personal falla, la glosa sigue el camino del corpus', () async {
      final mias = _PersonalesFalsas(['HOLA'])..fallan.add('HOLA');
      final r = await resolvedor(personales: mias).resolver(['HOLA']);
      expect(r.tokens, ['HOLA']);
      expect(r.envios.single.nombre, 'HOLA');
      expect(r.registros.single.origen, OrigenGlosa.red);
      expect(r.registros.single.motivo, 'personal_fallo:HOLA: sin conexión.');
    });

    test('si la personal no llega dentro del tope, tampoco bloquea', () async {
      final mias = _PersonalesFalsas(['HOLA'])..demora = const Duration(milliseconds: 300);
      final r = await resolvedor(personales: mias, limite: const Duration(milliseconds: 60))
          .resolver(['HOLA']);
      expect(r.tokens, ['HOLA']);
      expect(r.registros.single.motivo, contains('personal_fallo:tiempo_agotado'));
    });

    test('confirmada: Unity la anuncia por su clave, se mide y no se reenvía', () async {
      final mias = _PersonalesFalsas(['HOLA']);
      final res = resolvedor(personales: mias);
      await res.resolver(['HOLA']);
      res.marcarEnvio();
      confirmar(res, 'HOLA_UABCD1234', gunzip: 4, parse: 9);
      ahora = ahora.add(const Duration(milliseconds: 180));
      res.mensajeUnity('VITA_GLOSA_START:HOLA_UABCD1234');
      res.mensajeUnity('VITA_ANIMATION_DONE');
      await Future<void>.delayed(Duration.zero);
      final l = escritas.single;
      expect([fila(l, 'glosa'), fila(l, 'origen'), fila(l, 'motivo'), fila(l, 'gunzip_ms'),
          fila(l, 'parse_ms'), fila(l, 'hasta_inicio_ms')], ['HOLA', 'personal', 'red', '4', '9', '180']);

      mias.enCache.add('HOLA');
      final otra = await res.resolver(['HOLA']);
      expect(otra.envios, isEmpty);
      expect(otra.tokens, ['HOLA_UABCD1234']);
      expect(otra.registros.single.motivo, 'en_unity');
    });

    test('sin traza GZ: sin_confirmar con previsto=personal', () async {
      final res = resolvedor(personales: _PersonalesFalsas(['HOLA']));
      await res.resolver(['HOLA']);
      res.mensajeUnity('VITA_ANIMATION_DONE');
      await Future<void>.delayed(Duration.zero);
      expect([fila(escritas.single, 'origen'), fila(escritas.single, 'motivo')],
          ['sin_confirmar', 'red;previsto=personal gz=0/1']);
    });
  });

  group('glosas de la app (asset): la pausa entre palabras deletreadas', () {
    String col(String linea, String nombre) =>
        linea.split(',')[RegistroGlosa.cabeceraCsv.split(',').indexOf(nombre)];
    final frase = ['LETRA:A', 'LETRA:N', 'PAUSA_DELETREO', 'LETRA:L', 'LETRA:U', 'HOLA'];

    test('se entrega con VITA_GLOSA_GZ, origen asset, y no se busca en el corpus', () async {
      final r = await resolvedor(assets: _AssetsFalsos()).resolver(frase);
      expect(r.envios.map((e) => e.mensaje), [
        'VITA_GLOSA_GZ:PAUSA_DELETREO:/cache/assets/PAUSA_DELETREO.aaaa111122223333.json.gz',
        'VITA_GLOSA_GZ:HOLA:/cache/glosas/HOLA.h_HOLA.json.gz',
      ]);
      expect(r.tokens, frase);
      expect(r.registros.map((x) => '${x.glosa}:${x.origen.csv}:${x.indice}'),
          ['PAUSA_DELETREO:asset:asset', 'HOLA:red:raiz']);
      expect(corpus.pedidos, ['HOLA.json.gz']);
    });

    test('confirmada no se reenvía; tras UNITY_READY sí', () async {
      final res = resolvedor(assets: _AssetsFalsos());
      await res.resolver(frase);
      confirmar(res, 'PAUSA_DELETREO');
      confirmar(res, 'HOLA');
      final segunda = await res.resolver(frase);
      expect(segunda.envios, isEmpty);
      expect(segunda.registros.first.motivo, 'en_unity');

      res.mensajeUnity('UNITY_READY');
      final tercera = await res.resolver(frase);
      expect(tercera.envios.map((e) => e.nombre), ['PAUSA_DELETREO', 'HOLA']);
    });

    test('sin red ni índice la pausa llega igual', () async {
      corpus.indiceFalso = null;
      final r = await resolvedor(assets: _AssetsFalsos()).resolver(frase);
      expect(r.envios.map((e) => e.nombre), ['PAUSA_DELETREO']);
      expect(r.registros.map((x) => '${x.glosa}:${x.origen.csv}:${x.motivo}'),
          ['PAUSA_DELETREO:asset:', 'HOLA:resources:sin_indice']);
    });

    test('su VITA_GLOSA_START se mide y va al CSV con origen asset', () async {
      final res = resolvedor(assets: _AssetsFalsos());
      await res.resolver(frase);
      res.marcarEnvio();
      confirmar(res, 'PAUSA_DELETREO', gunzip: 1, parse: 1);
      ahora = ahora.add(const Duration(milliseconds: 900));
      res.mensajeUnity('VITA_GLOSA_START:PAUSA_DELETREO');
      res.mensajeUnity('VITA_ANIMATION_DONE');
      await Future<void>.delayed(Duration.zero);
      final l = escritas.firstWhere((x) => x.contains('PAUSA_DELETREO'));
      expect([col(l, 'origen'), col(l, 'indice'), col(l, 'bytes'), col(l, 'hasta_inicio_ms')],
          ['asset', 'asset', '2800', '900']);
    });

    test('si el asset falla, sigue el camino normal y queda anotado', () async {
      final r = await resolvedor(assets: _AssetsFalsos()..falla = true).resolver(frase);
      final p = r.registros.first;
      expect(p.origen, OrigenGlosa.resources);
      expect(p.motivo, startsWith('no_en_indice;sin_resources;asset_fallo:'));
    });
  });
}
