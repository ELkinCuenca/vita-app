import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'resaltado_glosas.dart';

/// Una glosa de la app lista en disco para entregarla con `VITA_GLOSA_GZ`.
class AssetLocal {
  const AssetLocal({
    required this.nombre,
    required this.hash,
    required this.ruta,
    required this.bytes,
    required this.deCache,
    required this.duracion,
  });

  /// Nombre de la glosa para Unity (`PAUSA_DELETREO`).
  final String nombre;

  /// 16 hex del sha256 del JSON del asset: cambia si cambia el asset.
  final String hash;

  /// Ruta del `.json.gz` en la caché.
  final String ruta;

  /// Tamaño del `.json.gz`.
  final int bytes;
  final bool deCache;
  final Duration duracion;
}

/// Glosas que no salen del corpus sino de la propia app.
abstract class FuenteAssets {
  bool contiene(String base);
  Future<AssetLocal> obtener(String base);
}

/// Glosas que la app trae como asset: no dependen de la red ni del índice.
///
/// Hoy solo [glosaPausaDeletreo], la pausa entre palabras deletreadas
/// (`pipeline/tools/generar_pausa_deletreo.py`). Se comprime una vez en
/// `{soporte}/corpus/assets/{NOMBRE}.{hash16}.json.gz`.
class AssetsEnApp implements FuenteAssets {
  AssetsEnApp({
    Future<List<int>> Function(String rutaAsset)? cargar,
    Future<Directory> Function()? directorio,
  })  : _cargar = cargar ?? _cargarDeBundle,
        _directorio = directorio ?? _directorioPorDefecto;

  static const Map<String, String> rutas = {
    glosaPausaDeletreo: 'assets/unity/pausa_deletreo.json',
  };

  final Future<List<int>> Function(String rutaAsset) _cargar;
  final Future<Directory> Function() _directorio;
  final Random _aleatorio = Random();

  static Future<List<int>> _cargarDeBundle(String ruta) async =>
      (await rootBundle.load(ruta)).buffer.asUint8List();

  static Future<Directory> _directorioPorDefecto() async {
    final soporte = await getApplicationSupportDirectory();
    final s = Platform.pathSeparator;
    return Directory('${soporte.path}${s}corpus${s}assets');
  }

  @override
  bool contiene(String base) => rutas.containsKey(base);

  @override
  Future<AssetLocal> obtener(String base) async {
    final reloj = Stopwatch()..start();
    final ruta = rutas[base];
    if (ruta == null) throw ArgumentError.value(base, 'base', 'no es una glosa de la app');
    final json = await _cargar(ruta);
    final hash = sha256.convert(json).toString().substring(0, 16);
    final dir = await _directorio();
    await dir.create(recursive: true);
    final destino = File('${dir.path}${Platform.pathSeparator}$base.$hash.json.gz');
    final enCache = await destino.exists();
    if (!enCache) {
      final tmp = File('${destino.path}.${_aleatorio.nextInt(1 << 32)}.tmp');
      await tmp.writeAsBytes(gzip.encode(json), flush: true);
      await tmp.rename(destino.path);
    }
    return AssetLocal(
      nombre: base,
      hash: hash,
      ruta: destino.path,
      bytes: await destino.length(),
      deCache: enCache,
      duracion: reloj.elapsed,
    );
  }
}
