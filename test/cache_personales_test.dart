import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vita_app/models/glosa_usuario.dart';
import 'package:vita_app/services/cache_personales.dart';
import 'package:vita_app/services/glosas_service.dart';

List<int> _json({String glosa = 'ORIGINAL', bool frames = true}) => utf8.encode(jsonEncode({
      'metadata': {'glosa': glosa, 'calidad_unity': 'ALTA', 'fps': 15},
      if (frames) 'frames': [
        {'t': 0.0, 'pose': [0.125, -0.5]},
      ],
    }));

String _sha(List<int> b) => sha256.convert(b).toString();

GlosaUsuario _g(String nombre, {String id = 'a1b2-c3', String? sha}) => GlosaUsuario(
      id: id,
      usuarioId: 'u1',
      nombre: nombre,
      estado: GlosaUsuario.estadoListo,
      jsonSha256: sha,
    );

void main() {
  late Directory tmp;
  late Map<String, List<int>> bucket;
  late List<String> pedidos;
  late CachePersonales cache;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('personales_');
    bucket = {};
    pedidos = [];
    cache = CachePersonales(
      directorio: () async => tmp,
      descargar: (g) async {
        pedidos.add(g.nombre);
        final b = bucket[g.nombre];
        if (b == null) throw const GlosaFailure('No se encontró el archivo de la glosa.');
        return b;
      },
    );
  });

  tearDown(() => tmp.delete(recursive: true));

  List<String> archivos() => tmp.listSync().map((e) => e.uri.pathSegments.last).toList()..sort();

  Map<String, dynamic> leer(String ruta) =>
      jsonDecode(utf8.decode(gzip.decode(File(ruta).readAsBytesSync()))) as Map<String, dynamic>;

  test('descarga, verifica, reescribe metadata.glosa con la clave y comprime', () async {
    final crudo = bucket['BANCO'] = _json();
    final sha = _sha(crudo);
    final p = await cache.obtener(_g('BANCO', sha: sha));

    expect(p.clave, 'BANCO_U${sha.substring(0, 8).toUpperCase()}');
    expect(p.deCache, isFalse);
    expect(archivos(), ['a1b2-c3_${sha.substring(0, 16)}_BANCO.json.gz']);
    final data = leer(p.ruta);
    expect(data['metadata']['glosa'], p.clave);
    expect(data['metadata']['calidad_unity'], 'ALTA');
    expect(data['frames'], [
      {'t': 0.0, 'pose': [0.125, -0.5]},
    ]);
    expect(p.bytes, File(p.ruta).lengthSync());
  });

  test('la segunda vez sale de caché sin descargar', () async {
    final sha = _sha(bucket['BANCO'] = _json());
    await cache.obtener(_g('BANCO', sha: sha));
    pedidos.clear();
    final p = await cache.obtener(_g('BANCO', sha: sha));
    expect(p.deCache, isTrue);
    expect(pedidos, isEmpty);
  });

  test('json_sha256 distinto: falla y no deja nada en disco', () async {
    bucket['BANCO'] = _json();
    await expectLater(cache.obtener(_g('BANCO', sha: 'f' * 64)),
        throwsA(isA<PersonalFailure>().having((e) => e.mensaje, 'mensaje', contains('json_sha256'))));
    expect(archivos(), isEmpty);
  });

  test('renombrar: nueva clave y se borra la copia anterior', () async {
    final crudo = _json();
    bucket['BANCO'] = crudo;
    bucket['MI_BANCO'] = crudo;
    final sha = _sha(crudo);
    await cache.obtener(_g('BANCO', sha: sha));
    final p = await cache.obtener(_g('MI_BANCO', sha: sha));
    expect(p.deCache, isFalse);
    expect(p.clave, startsWith('MI_BANCO_U'));
    expect(archivos(), ['a1b2-c3_${sha.substring(0, 16)}_MI_BANCO.json.gz']);
  });

  test('reprocesada (hash nuevo): se reemplaza la versión anterior', () async {
    final v1 = bucket['HOLA'] = _json(glosa: 'v1');
    await cache.obtener(_g('HOLA', sha: _sha(v1)));
    final v2 = bucket['HOLA'] = _json(glosa: 'v2');
    final p = await cache.obtener(_g('HOLA', sha: _sha(v2)));
    expect(archivos(), ['a1b2-c3_${_sha(v2).substring(0, 16)}_HOLA.json.gz']);
    expect(p.clave, 'HOLA_U${_sha(v2).substring(0, 8).toUpperCase()}');
  });

  test('"Subir JSON" (sin json_sha256): hash del contenido y caché por nombre', () async {
    final crudo = bucket['SUBIDA'] = _json();
    final p = await cache.obtener(_g('SUBIDA'));
    expect(p.clave, 'SUBIDA_U${_sha(crudo).substring(0, 8).toUpperCase()}');
    pedidos.clear();
    final otra = await cache.obtener(_g('SUBIDA'));
    expect(otra.deCache, isTrue);
    expect(otra.clave, p.clave);
    expect(pedidos, isEmpty);
  });

  test('un JSON sin frames no es una glosa', () async {
    bucket['MALA'] = _json(frames: false);
    await expectLater(cache.obtener(_g('MALA')), throwsA(isA<PersonalFailure>()));
    expect(archivos(), isEmpty);
  });

  test('fallo de descarga: PersonalFailure con el nombre', () async {
    await expectLater(
        cache.obtener(_g('NO_ESTA')),
        throwsA(isA<PersonalFailure>()
            .having((e) => e.mensaje, 'mensaje', 'NO_ESTA: No se encontró el archivo de la glosa.')));
  });

  test('limpiar borra lo que ya no está en la lista y los temporales', () async {
    final a = bucket['A1'] = _json(glosa: 'a');
    final b = bucket['B1'] = _json(glosa: 'b');
    final ga = _g('A1', id: 'id-a', sha: _sha(a));
    await cache.obtener(ga);
    await cache.obtener(_g('B1', id: 'id-b', sha: _sha(b)));
    File('${tmp.path}${Platform.pathSeparator}x.json.gz.123.tmp').writeAsStringSync('x');

    await cache.limpiar([ga]);
    expect(archivos(), ['id-a_${_sha(a).substring(0, 16)}_A1.json.gz']);
  });
}
