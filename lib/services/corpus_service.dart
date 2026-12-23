import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../config/supabase_config.dart';

/// Error del corpus remoto, ya traducido a un mensaje mostrable.
class CorpusFailure implements Exception {
  const CorpusFailure(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// El objeto no existe en el bucket (HTTP 404).
class CorpusNoEncontrado extends CorpusFailure {
  const CorpusNoEncontrado(super.mensaje);
}

/// Un objeto `.json.gz` del bucket del corpus (`SUPABASE_BUCKET_CORPUS`).
class ArchivoCorpus {
  const ArchivoCorpus({
    required this.objeto,
    required this.hash,
    required this.bytes,
    this.prefijo = '',
    this.calidad,
    this.frames,
  });

  factory ArchivoCorpus.fromJson(Map<String, dynamic> j) => ArchivoCorpus(
        objeto: j['f'] as String,
        hash: j['h'] as String,
        bytes: j['b'] as int,
        prefijo: j['p'] as String? ?? '',
        calidad: j['q'] as String?,
        frames: (j['fr'] as num?)?.toInt(),
      );

  static const String sufijo = '.json.gz';

  /// Nombre del objeto en el bucket: `MAS_VAR02.json.gz`.
  final String objeto;

  /// sha256 del `.json.gz` tal como está en el bucket, 16 hex.
  final String hash;

  /// Tamaño comprimido.
  final int bytes;

  /// Formato 2: carpeta de la versión donde está físicamente el objeto
  /// (`p`). Vacío = la raíz del bucket.
  final String prefijo;

  /// `calidad_unity` del JSON (`q`), si el índice la trae.
  final String? calidad;

  /// Frames (`fr`, formato 2).
  final int? frames;

  /// `MAS_VAR02`: el nombre con el que Unity indexa la variante.
  String get nombre => objeto.substring(0, objeto.length - sufijo.length);

  /// Ruta del objeto dentro del bucket.
  String get rutaEnBucket => prefijo.isEmpty ? objeto : '$prefijo/$objeto';
}

/// `_indice.json.gz`: qué archivos tiene cada glosa base.
///
/// Lo genera `vita_pipeline/generar_indice_corpus.py` (formato 1, en la raíz
/// del bucket) o el publicador de versiones (formato 2, en `{version}/`, con
/// `_actual.json` apuntando a él; `DISENO_corpus_remoto.md` §2.2).
class IndiceCorpus {
  IndiceCorpus._(this.formato, this.generado, this.glosas, this.version);

  static const Set<int> formatosSoportados = {1, 2};

  final int formato;
  final DateTime? generado;
  final Map<String, List<ArchivoCorpus>> glosas;

  /// Versión del corpus (formato 2), p. ej. `v5_7_7`. Null en el formato 1.
  final String? version;

  /// Para registros: la versión, o "raiz" para el índice de formato 1.
  String get etiqueta => version ?? 'raiz';

  int get totalArchivos =>
      glosas.values.fold(0, (total, lista) => total + lista.length);

  static IndiceCorpus fromJson(Map<String, dynamic> j) {
    final formato = j['formato'];
    if (!formatosSoportados.contains(formato)) {
      throw CorpusFailure(
          'El índice del corpus tiene un formato que esta versión de la app '
          'no conoce ($formato). Actualiza la app.');
    }
    try {
      final crudo = j['glosas'] as Map<String, dynamic>;
      return IndiceCorpus._(
        formato as int,
        DateTime.tryParse(j['generado'] as String? ?? ''),
        {
          for (final e in crudo.entries)
            e.key: [
              for (final a in e.value as List)
                ArchivoCorpus.fromJson(a as Map<String, dynamic>),
            ],
        },
        j['version'] as String?,
      );
    } catch (_) {
      throw const CorpusFailure('El índice del corpus está dañado.');
    }
  }

  /// Archivos de la glosa base de [token], o null si no está en el corpus.
  List<ArchivoCorpus>? archivosDe(String token) => glosas[claveBase(token)];

  static final RegExp _variante = RegExp(r'_VAR\d+$');

  /// Réplica de `NormalizarClaveGlosa` + `ObtenerGlosaBase` de
  /// LectorMediaPipe.cs. Tiene que coincidir con Unity y con el generador
  /// del índice, o una glosa existente parecería ausente.
  static String claveBase(String glosa) {
    var norm = glosa.trim().toUpperCase().replaceAll('-', '_').replaceAll(' ', '_');
    while (norm.contains('__')) {
      norm = norm.replaceAll('__', '_');
    }
    if (norm.startsWith('_')) norm = norm.substring(1);
    if (norm.endsWith('_')) norm = norm.substring(0, norm.length - 1);
    return norm.replaceFirst(_variante, '');
  }
}

/// `_actual.json`: qué versión del corpus está publicada y desde qué versión
/// de la app se puede leer. Es lo único mutable del bucket.
class PunteroCorpus {
  const PunteroCorpus({
    required this.version,
    required this.indice,
    required this.appMin,
    this.sha256Indice,
  });

  factory PunteroCorpus.fromJson(Map<String, dynamic> j) => PunteroCorpus(
        version: j['version'] as String,
        indice: j['indice'] as String,
        appMin: j['app_min'] as String,
        sha256Indice: j['sha256_indice'] as String?,
      );

  final String version;

  /// Ruta del índice en el bucket, p. ej. `v5_7_7/_indice.json.gz`.
  final String indice;

  /// Versión mínima de la app. Una app más vieja espera otros nombres de
  /// glosa (la 1.0.0 habla con el PLN v2.12, que pliega la Ñ en N) y sigue
  /// con el índice de la raíz.
  final String appMin;

  /// sha256 completo del `.json.gz` del índice.
  final String? sha256Indice;
}

enum OrigenIndice { red, disco }

/// Qué hay que tener en local para reproducir una frase.
class PlanDescarga {
  const PlanDescarga({required this.archivos, required this.noEncontradas});

  /// Sin repetidos, en el orden en que aparecen las glosas.
  final List<ArchivoCorpus> archivos;

  /// Tokens que no están en el índice. Las letras `LETRA:X` no cuentan:
  /// Unity las resuelve con su propio alfabeto.
  final List<String> noEncontradas;

  int get bytesTotales => archivos.fold(0, (t, a) => t + a.bytes);
}

/// Un `.json.gz` disponible en disco.
class ArchivoLocal {
  const ArchivoLocal({
    required this.archivo,
    required this.ruta,
    required this.deCache,
    required this.duracion,
  });

  final ArchivoCorpus archivo;

  /// Ruta del `.json.gz` en la caché. Se expone la ruta y no el contenido
  /// porque aún no está decidido si a Unity le llega el JSON, la ruta del
  /// JSON descomprimido o esta misma ruta.
  final String ruta;

  final bool deCache;
  final Duration duracion;
}

class ResultadoDescarga {
  const ResultadoDescarga({required this.listos, required this.fallos});

  final List<ArchivoLocal> listos;
  final Map<ArchivoCorpus, CorpusFailure> fallos;
}

/// Descarga y caché del corpus oficial desde Supabase Storage.
///
/// Los archivos se guardan comprimidos, tal como vienen del bucket, en una
/// caché LRU de [maxArchivos] con desalojo explícito. La clave incluye el
/// hash del índice: si una glosa se re-puntúa, su hash cambia y se vuelve a
/// descargar, y la versión vieja se borra.
///
/// La descompresión va aparte ([descomprimir]) para que quien consuma el
/// servicio decida si la necesita.
class CorpusService {
  CorpusService({
    http.Client? client,
    Uri? urlBase,
    Future<Directory> Function()? directorio,
    DateTime Function()? reloj,
    this.maxArchivos = 200,
    this.concurrencia = 4,
    this.timeout = const Duration(seconds: 30),
    this.versionApp = versionAppPorDefecto,
  })  : _client = client ?? http.Client(),
        _urlBase = urlBase,
        _directorio = directorio ?? _directorioPorDefecto,
        _reloj = reloj ?? DateTime.now;

  /// Versión de la app (la de `pubspec.yaml`; un test comprueba que coincidan).
  static const String versionAppPorDefecto = '1.0.1';

  static const String nombreIndice = '_indice.json.gz';
  static const String nombreActual = '_actual.json';
  static const String _bucket = SupabaseConfig.bucketCorpus;
  static const String _subcarpetaGlosas = 'glosas';

  final http.Client _client;
  final Uri? _urlBase;
  final Future<Directory> Function() _directorio;
  final DateTime Function() _reloj;
  final int maxArchivos;
  final int concurrencia;
  final Duration timeout;
  final String versionApp;

  IndiceCorpus? _indice;
  OrigenIndice? _origenIndice;
  Directory? _raiz;

  /// Serializa los desalojos: varias descargas en paralelo terminan casi a
  /// la vez y no deben borrar la misma entrada dos veces.
  Future<void> _candado = Future.value();

  final Random _aleatorio = Random();

  IndiceCorpus? get indice => _indice;
  OrigenIndice? get origenIndice => _origenIndice;

  static Future<Directory> _directorioPorDefecto() async {
    final soporte = await getApplicationSupportDirectory();
    return Directory('${soporte.path}${Platform.pathSeparator}corpus');
  }

  Uri get _base {
    final dada = _urlBase;
    if (dada != null) return dada;
    if (!SupabaseConfig.isConfigured || _bucket.isEmpty) {
      throw const CorpusFailure('Faltan las credenciales de Supabase.');
    }
    return Uri.parse(
        '${SupabaseConfig.url}/storage/v1/object/public/$_bucket/');
  }

  Uri _url(String objeto) => _base.resolveUri(Uri(path: objeto));

  /// GET de un objeto del bucket. Todo fallo sale como [CorpusFailure]
  /// con [etiqueta] delante.
  Future<List<int>> _descargar(String objeto, String etiqueta) async {
    final url = _url(objeto);
    final http.Response r;
    try {
      r = await _client.get(url).timeout(timeout);
    } on TimeoutException {
      throw CorpusFailure('$etiqueta: la descarga tardó demasiado.');
    } on Exception {
      throw CorpusFailure('$etiqueta: sin conexión.');
    }
    if (r.statusCode == 404) {
      throw CorpusNoEncontrado('$etiqueta: no está en el corpus en línea.');
    }
    if (r.statusCode != 200) {
      throw CorpusFailure('$etiqueta: HTTP ${r.statusCode}.');
    }
    return r.bodyBytes;
  }

  Future<Directory> _carpeta([String? sub]) async {
    final raiz = _raiz ??= await _directorio();
    final dir = sub == null
        ? raiz
        : Directory('${raiz.path}${Platform.pathSeparator}$sub');
    await dir.create(recursive: true);
    return dir;
  }

  File _en(Directory dir, String nombre) =>
      File('${dir.path}${Platform.pathSeparator}$nombre');

  // ── Índice ──────────────────────────────────────────────────────

  /// Pide el índice a la red y, si no hay red, usa la copia en disco.
  ///
  /// Es lo que la app hace al abrirse. Una respuesta de red que no se puede
  /// leer no sustituye a la copia buena que hubiera en disco.
  ///
  /// Qué índice: el que publica `_actual.json` si esta app cumple su
  /// `app_min`; si no, o si no hay puntero, el de formato 1 de la raíz.
  Future<IndiceCorpus> revalidarIndice() async {
    final IndiceCorpus indice;
    List<int> bytes;
    try {
      final (ruta, sha) = await _indiceVigente();
      bytes = await _descargar(ruta, 'Índice del corpus');
      if (sha != null && sha256.convert(bytes).toString() != sha) {
        // El índice publicado no es el que anuncia _actual.json: nunca se
        // usa. Primero la última copia válida en disco; si no la hay, el
        // índice de la raíz. Nunca se queda sin índice si hay red.
        final local = await _indiceEnDisco();
        if (local != null) return _fijarIndice(local, OrigenIndice.disco);
        bytes = await _descargar(nombreIndice, 'Índice del corpus');
      }
      indice = await _leerIndice(bytes);
    } on CorpusFailure {
      final local = await _indiceEnDisco();
      if (local != null) return _fijarIndice(local, OrigenIndice.disco);
      rethrow;
    }

    try {
      await _escribirAtomico(_en(await _carpeta(), nombreIndice), bytes);
    } on FileSystemException {
      // Sin copia en disco el índice sigue valiendo en memoria; solo se
      // pierde el respaldo para la próxima vez sin red.
    }
    return _fijarIndice(indice, OrigenIndice.red);
  }

  /// Ruta del índice que corresponde a esta app y su sha256, si lo hay.
  ///
  /// Sin red, el error sube y [revalidarIndice] usa la copia en disco. Un
  /// puntero ausente o ilegible no es motivo para quedarse sin corpus: se
  /// usa el índice de la raíz.
  Future<(String, String?)> _indiceVigente() async {
    final PunteroCorpus puntero;
    try {
      final bytes = await _descargar(nombreActual, 'Versión del corpus');
      puntero = PunteroCorpus.fromJson(
          jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>);
    } on CorpusNoEncontrado {
      return (nombreIndice, null);
    } on CorpusFailure {
      rethrow;
    } catch (_) {
      return (nombreIndice, null);
    }
    if (compararVersiones(versionApp, puntero.appMin) < 0) {
      return (nombreIndice, null);
    }
    return (puntero.indice, puntero.sha256Indice);
  }

  /// Compara versiones `1.2.3` (ignora `+build`). Negativo si a < b.
  static int compararVersiones(String a, String b) {
    List<int> partes(String v) => v
        .split('+')
        .first
        .split('.')
        .map((p) => int.tryParse(p.trim()) ?? 0)
        .toList();
    final x = partes(a), y = partes(b);
    for (var i = 0; i < max(x.length, y.length); i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d;
    }
    return 0;
  }

  /// El índice en memoria; si no lo hay, el de disco; si tampoco, la red.
  Future<IndiceCorpus> obtenerIndice() async {
    final enMemoria = _indice;
    if (enMemoria != null) return enMemoria;
    final local = await _indiceEnDisco();
    if (local != null) return _fijarIndice(local, OrigenIndice.disco);
    return revalidarIndice();
  }

  IndiceCorpus _fijarIndice(IndiceCorpus indice, OrigenIndice origen) {
    _indice = indice;
    _origenIndice = origen;
    return indice;
  }

  Future<IndiceCorpus?> _indiceEnDisco() async {
    final f = _en(await _carpeta(), nombreIndice);
    if (!await f.exists()) return null;
    try {
      return await _leerIndice(await f.readAsBytes());
    } on CorpusFailure {
      return null;
    }
  }

  static Future<IndiceCorpus> _leerIndice(List<int> gz) async {
    final Map<String, dynamic> json;
    try {
      json = await Isolate.run(() =>
          jsonDecode(utf8.decode(gzip.decode(gz))) as Map<String, dynamic>);
    } catch (_) {
      throw const CorpusFailure('El índice del corpus está dañado.');
    }
    return IndiceCorpus.fromJson(json);
  }

  // ── Plan ────────────────────────────────────────────────────────

  PlanDescarga planificar(IndiceCorpus indice, List<String> tokens) {
    final vistos = <String>{};
    final archivos = <ArchivoCorpus>[];
    final noEncontradas = <String>[];

    for (final token in tokens) {
      final t = token.trim();
      if (t.isEmpty || t.toUpperCase().startsWith('LETRA:')) continue;
      final lista = indice.archivosDe(t);
      if (lista == null) {
        noEncontradas.add(t);
        continue;
      }
      for (final a in lista) {
        if (vistos.add(a.objeto)) archivos.add(a);
      }
    }
    return PlanDescarga(archivos: archivos, noEncontradas: noEncontradas);
  }

  // ── Archivos ────────────────────────────────────────────────────

  /// Deja [archivo] en la caché y devuelve su ruta. Descarga solo si no está.
  ///
  /// [protegidos] son los nombres que no se pueden desalojar al hacer
  /// sitio: los del lote en curso.
  Future<ArchivoLocal> obtenerArchivo(
    ArchivoCorpus archivo, {
    Set<String> protegidos = const {},
  }) async {
    final reloj = Stopwatch()..start();
    final dir = await _carpeta(_subcarpetaGlosas);
    final destino = _en(dir, _nombreEnCache(archivo));

    if (await destino.exists()) {
      await _tocar(destino);
      return ArchivoLocal(
        archivo: archivo,
        ruta: destino.path,
        deCache: true,
        duracion: reloj.elapsed,
      );
    }

    final bytes = await _descargar(archivo.rutaEnBucket, archivo.nombre);

    final hash = sha256.convert(bytes).toString().substring(0, 16);
    if (hash != archivo.hash) {
      throw CorpusFailure(
          '${archivo.nombre}: el contenido no coincide con el índice.');
    }

    await _escribirAtomico(destino, bytes);
    await _tocar(destino);
    await _conCandado(() async {
      await _borrarOtrasVersiones(dir, archivo);
      await _desalojar(dir, {...protegidos, archivo.nombre});
    });

    return ArchivoLocal(
      archivo: archivo,
      ruta: destino.path,
      deCache: false,
      duracion: reloj.elapsed,
    );
  }

  /// Obtiene varios archivos con [concurrencia] descargas a la vez.
  ///
  /// Un fallo no detiene al resto: cada archivo termina en [listos] o en
  /// [fallos]. El orden de [listos] es el de [archivos].
  Future<ResultadoDescarga> obtenerArchivos(
      List<ArchivoCorpus> archivos) async {
    final protegidos = {for (final a in archivos) a.nombre};
    final resultados = List<ArchivoLocal?>.filled(archivos.length, null);
    final fallos = <ArchivoCorpus, CorpusFailure>{};
    var siguiente = 0;

    Future<void> trabajador() async {
      while (siguiente < archivos.length) {
        final i = siguiente++;
        try {
          resultados[i] =
              await obtenerArchivo(archivos[i], protegidos: protegidos);
        } on CorpusFailure catch (e) {
          fallos[archivos[i]] = e;
        }
      }
    }

    await Future.wait([
      for (var w = 0; w < min(concurrencia, archivos.length); w++)
        trabajador(),
    ]);
    return ResultadoDescarga(
      listos: resultados.whereType<ArchivoLocal>().toList(),
      fallos: fallos,
    );
  }

  /// Descomprime un `.json.gz` fuera del hilo de la interfaz.
  static Future<String> descomprimir(String rutaGz) async {
    try {
      return await Isolate.run(
          () => utf8.decode(gzip.decode(File(rutaGz).readAsBytesSync())));
    } on FileSystemException {
      throw CorpusFailure('No se encontró $rutaGz en la caché.');
    } catch (_) {
      throw CorpusFailure('El archivo $rutaGz está dañado.');
    }
  }

  // ── Caché ───────────────────────────────────────────────────────

  static String _nombreEnCache(ArchivoCorpus a) =>
      '${a.nombre}.${a.hash}${ArchivoCorpus.sufijo}';

  Future<List<File>> _entradas(Directory dir) async => [
        await for (final e in dir.list())
          if (e is File && e.path.endsWith(ArchivoCorpus.sufijo)) e,
      ];

  static String _nombreDe(File f) {
    final base = f.uri.pathSegments.last;
    return base.substring(0, base.indexOf('.'));
  }

  Future<void> _tocar(File f) async {
    try {
      await f.setLastModified(_reloj());
    } on FileSystemException {
      // Sin fecha nueva el archivo solo pierde prioridad en el LRU.
    }
  }

  Future<void> _borrarOtrasVersiones(Directory dir, ArchivoCorpus a) async {
    final vigente = _nombreEnCache(a);
    for (final f in await _entradas(dir)) {
      if (_nombreDe(f) == a.nombre && !f.path.endsWith(vigente)) {
        await _borrar(f);
      }
    }
  }

  Future<void> _desalojar(Directory dir, Set<String> protegidos) async {
    final entradas = await _entradas(dir);
    var sobran = entradas.length - maxArchivos;
    if (sobran <= 0) return;

    final fechas = {for (final f in entradas) f: await f.lastModified()};
    entradas.sort((a, b) => fechas[a]!.compareTo(fechas[b]!));
    for (final f in entradas) {
      if (sobran <= 0) break;
      if (protegidos.contains(_nombreDe(f))) continue;
      await _borrar(f);
      sobran--;
    }
  }

  Future<void> _borrar(File f) async {
    try {
      await f.delete();
    } on FileSystemException {
      // Ya no estaba.
    }
  }

  Future<void> _conCandado(Future<void> Function() accion) {
    final hecho = _candado.then((_) => accion());
    _candado = hecho.catchError((_) {});
    return hecho;
  }

  /// Escribe en un temporal y renombra: una descarga cortada nunca deja un
  /// archivo a medias con nombre válido en la caché.
  Future<void> _escribirAtomico(File destino, List<int> bytes) async {
    final tmp = File('${destino.path}.${_aleatorio.nextInt(1 << 32)}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(destino.path);
  }

  Future<({int archivos, int bytes})> tamanoCache() async {
    final entradas = await _entradas(await _carpeta(_subcarpetaGlosas));
    var bytes = 0;
    for (final f in entradas) {
      bytes += await f.length();
    }
    return (archivos: entradas.length, bytes: bytes);
  }

  /// Borra las glosas en caché, temporales huérfanos incluidos. El índice
  /// se conserva.
  Future<void> vaciarCache() async {
    final dir = await _carpeta(_subcarpetaGlosas);
    await _conCandado(() async {
      await for (final e in dir.list()) {
        if (e is File) await _borrar(e);
      }
    });
  }

  void cerrar() => _client.close();
}
