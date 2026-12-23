import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import '../models/glosa_usuario.dart';
import 'glosas_service.dart';

class PersonalFailure implements Exception {
  const PersonalFailure(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// Una glosa personal lista en disco para entregarla con `VITA_GLOSA_GZ`.
class PersonalLocal {
  const PersonalLocal({
    required this.glosa,
    required this.clave,
    required this.ruta,
    required this.bytes,
    required this.deCache,
    required this.duracion,
  });

  final GlosaUsuario glosa;

  /// `{NOMBRE}_U{sha8}`: nombre del archivo para Unity y valor de
  /// `metadata.glosa`, así que es también la glosa base con la que Unity la
  /// registra. No choca con ninguna glosa del corpus ni del `Resources`.
  final String clave;

  /// Ruta del `.json.gz` reescrito.
  final String ruta;

  /// Tamaño del `.json.gz`.
  final int bytes;
  final bool deCache;
  final Duration duracion;
}

/// Bytes del JSON de una glosa personal tal como está en el bucket.
typedef DescargadorPersonal = Future<List<int>> Function(GlosaUsuario glosa);

/// Caché en disco de las glosas personales, listas para Unity.
///
/// Cada glosa se descarga del bucket privado `usuarios`, se verifica contra
/// `json_sha256`, se le reescribe `metadata.glosa` con su [PersonalLocal.clave]
/// y se guarda comprimida en `personales/{id}_{sha16}_{NOMBRE}.json.gz`. El
/// nombre va en el archivo porque la clave lo incluye: renombrar la glosa
/// obliga a reescribirla. Al guardar una versión se borran las demás de la
/// misma glosa.
///
/// Las glosas de "Subir JSON" no tienen `json_sha256`: el hash se calcula al
/// descargar y, como su contenido no cambia (el usuario solo puede renombrarlas
/// o borrarlas), vale la copia en caché con el mismo nombre.
class CachePersonales {
  CachePersonales({
    DescargadorPersonal? descargar,
    Future<Directory> Function()? directorio,
    this.timeout = const Duration(seconds: 30),
  })  : _descargar = descargar ?? GlosasService().descargarJson,
        _directorio = directorio ?? _directorioPorDefecto;

  static const String subcarpeta = 'personales';
  static const String sufijo = '.json.gz';

  final DescargadorPersonal _descargar;
  final Future<Directory> Function() _directorio;
  final Duration timeout;
  final Random _aleatorio = Random();
  Directory? _dir;

  static Future<Directory> _directorioPorDefecto() async {
    final soporte = await getApplicationSupportDirectory();
    final s = Platform.pathSeparator;
    return Directory('${soporte.path}${s}corpus$s$subcarpeta');
  }

  Future<Directory> _carpeta() async {
    final dir = _dir ??= await _directorio();
    await dir.create(recursive: true);
    return dir;
  }

  /// `{NOMBRE}_U{sha8}`, en mayúsculas como las claves de Unity.
  static String clave(String nombre, String sha256Hex) =>
      '${nombre.trim().toUpperCase()}_U${sha256Hex.substring(0, 8).toUpperCase()}';

  static String _nombreArchivo(GlosaUsuario g, String sha256Hex) =>
      '${g.id}_${sha256Hex.substring(0, 16).toLowerCase()}_${g.nombre.trim().toUpperCase()}$sufijo';

  File _en(Directory dir, String nombre) =>
      File('${dir.path}${Platform.pathSeparator}$nombre');

  static String _base(FileSystemEntity f) => f.uri.pathSegments.last;

  /// Deja [glosa] lista en disco. Descarga solo si no está.
  Future<PersonalLocal> obtener(GlosaUsuario glosa) async {
    final reloj = Stopwatch()..start();
    final dir = await _carpeta();

    final previa = await _enCache(dir, glosa);
    if (previa != null) {
      final (archivo, sha16) = previa;
      return PersonalLocal(
        glosa: glosa,
        clave: clave(glosa.nombre, sha16),
        ruta: archivo.path,
        bytes: await archivo.length(),
        deCache: true,
        duracion: reloj.elapsed,
      );
    }

    final List<int> crudo;
    try {
      crudo = await _descargar(glosa).timeout(timeout);
    } on TimeoutException {
      throw PersonalFailure('${glosa.nombre}: la descarga tardó demasiado.');
    } on GlosaFailure catch (e) {
      throw PersonalFailure('${glosa.nombre}: ${e.mensaje}');
    } catch (_) {
      throw PersonalFailure('${glosa.nombre}: sin conexión.');
    }

    final sha = sha256.convert(crudo).toString();
    final esperado = glosa.jsonSha256?.toLowerCase();
    if (esperado != null && esperado.isNotEmpty && sha != esperado) {
      throw PersonalFailure('${glosa.nombre}: el contenido no coincide con json_sha256.');
    }

    final k = clave(glosa.nombre, sha);
    final List<int> gz;
    try {
      gz = await Isolate.run(() => reescribir(crudo, k));
    } catch (_) {
      throw PersonalFailure('${glosa.nombre}: el archivo no es un JSON de glosa válido.');
    }

    final destino = _en(dir, _nombreArchivo(glosa, sha));
    await _escribirAtomico(destino, gz);
    await _borrarOtrasVersiones(dir, glosa, destino);
    return PersonalLocal(
      glosa: glosa,
      clave: k,
      ruta: destino.path,
      bytes: gz.length,
      deCache: false,
      duracion: reloj.elapsed,
    );
  }

  /// La copia vigente de [g] y los 16 hex de su hash, o null.
  Future<(File, String)?> _enCache(Directory dir, GlosaUsuario g) async {
    final sha = g.jsonSha256?.toLowerCase();
    if (sha != null && sha.isNotEmpty) {
      final f = _en(dir, _nombreArchivo(g, sha));
      return await f.exists() ? (f, sha.substring(0, 16)) : null;
    }
    final prefijo = '${g.id}_';
    final final_ = '_${g.nombre.trim().toUpperCase()}$sufijo';
    await for (final e in dir.list()) {
      final n = _base(e);
      if (e is File && n.startsWith(prefijo) && n.endsWith(final_)) {
        final sha16 = n.substring(prefijo.length, prefijo.length + 16);
        if (RegExp(r'^[0-9a-f]{16}$').hasMatch(sha16)) return (e, sha16);
      }
    }
    return null;
  }

  /// JSON de la glosa con `metadata.glosa` = [clave], comprimido. Lanza
  /// [FormatException] si no tiene `metadata` y `frames`.
  static List<int> reescribir(List<int> crudo, String clave) {
    final data = jsonDecode(utf8.decode(crudo));
    if (data is! Map<String, dynamic> || data['frames'] is! List || data['metadata'] is! Map) {
      throw const FormatException('no es un JSON de glosa');
    }
    (data['metadata'] as Map)['glosa'] = clave;
    return gzip.encode(utf8.encode(jsonEncode(data)));
  }

  /// Borra las copias de glosas que ya no están en [vigentes] (borradas,
  /// de otra cuenta o renombradas) y los temporales huérfanos.
  Future<void> limpiar(Iterable<GlosaUsuario> vigentes) async {
    final dir = await _carpeta();
    final validos = [
      for (final g in vigentes) ('${g.id}_', '_${g.nombre.trim().toUpperCase()}$sufijo'),
    ];
    await for (final e in dir.list()) {
      if (e is! File) continue;
      final n = _base(e);
      if (!validos.any((v) => n.startsWith(v.$1) && n.endsWith(v.$2))) await _borrar(e);
    }
  }

  Future<void> _borrarOtrasVersiones(Directory dir, GlosaUsuario g, File vigente) async {
    final prefijo = '${g.id}_';
    final nombreVigente = _base(vigente);
    await for (final e in dir.list()) {
      final n = _base(e);
      if (e is File && n.startsWith(prefijo) && n.endsWith(sufijo) && n != nombreVigente) {
        await _borrar(e);
      }
    }
  }

  Future<void> _borrar(File f) async {
    try {
      await f.delete();
    } on FileSystemException {
      // Ya no estaba.
    }
  }

  /// Temporal y renombrado: un corte nunca deja un archivo a medias.
  Future<void> _escribirAtomico(File destino, List<int> bytes) async {
    final tmp = File('${destino.path}.${_aleatorio.nextInt(1 << 32)}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(destino.path);
  }
}
