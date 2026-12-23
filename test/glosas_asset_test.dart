import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vita_app/services/glosas_asset.dart';
import 'package:vita_app/services/resaltado_glosas.dart';

void main() {
  late Directory tmp;
  late List<int> json;
  late int cargas;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('assets_');
    json = utf8.encode('{"metadata":{"glosa":"PAUSA_DELETREO"},"frames":[{"frame":0}]}');
    cargas = 0;
  });
  tearDown(() => tmp.delete(recursive: true));

  AssetsEnApp fuente() => AssetsEnApp(
        directorio: () async => tmp,
        cargar: (ruta) async {
          cargas++;
          expect(ruta, 'assets/unity/pausa_deletreo.json');
          return json;
        },
      );

  test('solo la pausa es una glosa de la app', () {
    expect(fuente().contiene(glosaPausaDeletreo), isTrue);
    expect(fuente().contiene('HOLA'), isFalse);
  });

  test('comprime el asset en la caché y la segunda vez lo reutiliza', () async {
    final a = await fuente().obtener(glosaPausaDeletreo);
    expect(a.nombre, 'PAUSA_DELETREO');
    expect(a.deCache, isFalse);
    expect(a.ruta, endsWith('PAUSA_DELETREO.${a.hash}.json.gz'));
    expect(gzip.decode(File(a.ruta).readAsBytesSync()), json);
    expect(a.bytes, File(a.ruta).lengthSync());

    final b = await fuente().obtener(glosaPausaDeletreo);
    expect(b.deCache, isTrue);
    expect(b.hash, a.hash);
    expect(cargas, 2); // el asset se lee siempre (para su hash); solo no se recomprime
  });

  test('un asset nuevo (otro hash) va a otro archivo', () async {
    final a = await fuente().obtener(glosaPausaDeletreo);
    json = utf8.encode('{"metadata":{"glosa":"PAUSA_DELETREO"},"frames":[{"frame":0},{"frame":1}]}');
    final b = await fuente().obtener(glosaPausaDeletreo);
    expect(b.hash, isNot(a.hash));
    expect(b.deCache, isFalse);
  });
}
