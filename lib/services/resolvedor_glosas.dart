import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'cache_personales.dart';
import 'corpus_service.dart';
import 'glosas_asset.dart';
import 'glosas_personales.dart';
import 'unity_protocolo.dart';

/// De dónde salió una glosa de la frase.
enum OrigenGlosa {
  /// Glosa que trae la app como asset (la pausa entre palabras deletreadas).
  /// No depende de la red; el motivo dice si Unity ya la tenía.
  asset('asset'),

  /// Glosa personal de la cuenta ("Usar mis señas"). El motivo dice si salió
  /// de la caché, de la red o si Unity ya la tenía.
  personal('personal'),

  /// Unity ya la tenía registrada en esta sesión: no se reenvía.
  unity('unity'),

  /// Todas sus variantes estaban en la caché de disco.
  cache('cache'),

  /// Al menos una variante se descargó del corpus en línea.
  red('red'),

  /// No llegó del corpus en línea: Unity la busca en el `Resources` del APK.
  resources('resources'),

  /// Se entregó (caché o red), pero Unity no devolvió el `[VITA-TIMING] GZ`
  /// de todas sus variantes antes de `VITA_ANIMATION_DONE`.
  sinConfirmar('sin_confirmar');

  const OrigenGlosa(this.csv);

  /// Valor de la columna `origen` del CSV.
  final String csv;
}

/// Una variante que hay que entregar a Unity con `VITA_GLOSA_GZ`.
class EnvioGz {
  const EnvioGz({required this.nombre, required this.ruta, required this.clave});

  /// Archivo sin `.json.gz` (`BANCO_VAR02`).
  final String nombre;

  /// Ruta del `.json.gz` en la caché.
  final String ruta;

  /// `objeto|hash`: identifica la versión exacta que tiene Unity.
  final String clave;

  String get mensaje => UnityProtocolo.glosaGz(nombre, ruta);
}

/// Tiempos de una glosa de una frase, para la tabla del artículo.
class RegistroGlosa {
  RegistroGlosa({
    required this.frase,
    required this.glosa,
    required this.origen,
    required this.indice,
    this.motivo = '',
  });

  final int frase;
  final String glosa;
  OrigenGlosa origen;
  final String indice;
  String motivo;
  int archivos = 0;
  int bytes = 0;

  /// Lo que tardó la variante más lenta (caché o red), en ms.
  int? descargaMs;

  /// Descompresión y lectura en Unity, sumadas sobre sus variantes.
  int gunzipMs = 0;
  int parseMs = 0;

  /// Desde que se envía la frase a Unity hasta su `VITA_GLOSA_START`.
  int? hastaInicioMs;

  /// Clave `{NOMBRE}_U{sha8}` con la que Unity anuncia la glosa personal.
  String? clavePersonal;

  /// Variantes entregadas con `VITA_GLOSA_GZ` en esta frase.
  int enviados = 0;

  /// Entregadas cuyo `[VITA-TIMING] GZ` aún no llega: archivo → `objeto|hash`.
  final Map<String, String> pendientesGz = {};

  static const String cabeceraCsv = 'fecha,frase,glosa,origen,motivo,indice,'
      'archivos,bytes,descarga_ms,gunzip_ms,parse_ms,hasta_inicio_ms';

  String aCsv(DateTime fecha) {
    String c(Object? v) {
      final s = v?.toString() ?? '';
      return s.contains(',') || s.contains('"') ? '"${s.replaceAll('"', '""')}"' : s;
    }

    return [
      fecha.toUtc().toIso8601String(), frase, glosa, origen.csv, motivo, indice,
      archivos, bytes, descargaMs, gunzipMs, parseMs, hastaInicioMs,
    ].map(c).join(',');
  }
}

class ResolucionFrase {
  const ResolucionFrase({
    required this.envios,
    required this.tokens,
    required this.claves,
    required this.registros,
    required this.duracion,
    required this.tiempoAgotado,
  });

  /// Los tokens para `RecibirGlosasDesdeFlutter`: los del PLN, con cada glosa
  /// personal cambiada por su clave.
  final List<String> tokens;

  /// Clave personal → glosa del PLN, para resaltar la franja cuando Unity
  /// anuncia la clave en `VITA_GLOSA_START`.
  final Map<String, String> claves;

  /// En el orden en que Unity debe recibirlos (por glosa: base, `_VAR02`…).
  final List<EnvioGz> envios;
  final List<RegistroGlosa> registros;
  final Duration duracion;
  final bool tiempoAgotado;
}

/// Destino de las líneas CSV de las mediciones.
typedef EscritorMediciones = Future<void> Function(List<String> lineas);

/// Glosas base que trae el `Resources/JSON_VITA` del APK, o null si la app no
/// tiene la lista.
typedef CargadorResources = Future<Set<String>?> Function();

/// Decide de dónde sale cada glosa de una frase y prepara lo que hay que
/// entregar a Unity antes de reproducirla.
///
/// Prioridad: glosas de la app (asset) → personal ("Usar mis señas") →
/// corpus en línea (caché o red)
/// → `Resources` del APK. Una glosa personal que no se pueda obtener sigue el
/// camino del corpus. Si la glosa está en `Resources`, solo se entrega con
/// todas sus variantes: Unity elige la mejor entre las que tiene, y una
/// entrega a medias le impediría completar las demás desde `Resources`. Si
/// no está, se entregan las variantes que llegaron. Sin la lista de
/// `Resources` se supone que todas están (todo o nada).
///
/// Las descargas tienen un tope de [limite]: lo que no llegue a tiempo queda
/// para `Resources` en esta frase, y la descarga sigue y queda en caché para
/// la siguiente.
///
/// Una variante entregada solo cuenta como registrada en Unity cuando llega
/// su `[VITA-TIMING] GZ`; hasta entonces el origen es provisional.
class ResolvedorGlosas {
  ResolvedorGlosas({
    required CorpusService corpus,
    this.limite = const Duration(seconds: 8),
    EscritorMediciones? escritor,
    CargadorResources? resources,
    FuentePersonales? personales,
    FuenteAssets? assets,
    DateTime Function()? reloj,
  })  : _corpus = corpus,
        _personales = personales,
        _assets = assets,
        _escritor = escritor ?? escribirMedicionesCsv,
        _cargadorResources = resources ?? cargarGlosasResources,
        _reloj = reloj ?? DateTime.now;

  final CorpusService _corpus;
  final FuentePersonales? _personales;
  final FuenteAssets? _assets;
  final Duration limite;
  final EscritorMediciones _escritor;
  final CargadorResources _cargadorResources;
  final DateTime Function() _reloj;

  Future<Set<String>?>? _resources;

  /// La lista no cambia mientras corre la app: se lee una vez.
  Future<Set<String>?> _basesResources() =>
      _resources ??= _cargadorResources().catchError((_) => null);

  /// Versiones (`objeto|hash`, o `personal|{clave}`) que Unity tiene
  /// registradas en esta sesión.
  final Set<String> _enUnity = {};

  int _frase = 0;
  List<RegistroGlosa> _enCurso = [];
  DateTime? _tEnvio;

  /// Unity arrancó de nuevo (`UNITY_READY`): ya no tiene nada registrado.
  void unityReiniciado() => _enUnity.clear();

  static String _clave(ArchivoCorpus a) => '${a.objeto}|${a.hash}';

  static Duration _quedan(Duration limite, Stopwatch reloj) {
    final d = limite - reloj.elapsed;
    return d.isNegative ? Duration.zero : d;
  }

  /// [usarPersonales]: el ajuste "Usar mis señas".
  Future<ResolucionFrase> resolver(List<String> tokens, {bool usarPersonales = true}) async {
    await _volcar(); // una frase anterior que no terminó
    _frase++;
    final inicio = _reloj();
    final reloj = Stopwatch()..start();

    final bases = <String>[];
    for (final t in tokens) {
      if (t.trim().isEmpty || t.toUpperCase().startsWith('LETRA:')) continue;
      final b = IndiceCorpus.claveBase(t);
      if (!bases.contains(b)) bases.add(b);
    }

    // 0. Glosas de la app (asset): locales, no dependen de la red ni del índice.
    final assets = <String, AssetLocal>{};
    final fallosAsset = <String, String>{};
    final fa = _assets;
    if (fa != null) {
      for (final b in bases.where(fa.contiene)) {
        try {
          assets[b] = await fa.obtener(b).timeout(_quedan(limite, reloj));
        } catch (e) {
          fallosAsset[b] = '$e';
        }
      }
    }

    // 1. Personales, dentro del mismo tope. Las que no lleguen siguen el
    //    camino del corpus en esta frase y quedan en caché para la siguiente.
    final personales = <String, PersonalLocal>{};
    final fallosPersonal = <String, String>{};
    final fuente = _personales;
    if (usarPersonales && fuente != null && bases.isNotEmpty) {
      IndicePersonal? ip;
      try {
        ip = await fuente.indice().timeout(_quedan(limite, reloj));
      } catch (_) {
        ip = null;
      }
      final candidatas = {
        for (final b in bases)
          if (!assets.containsKey(b)) b: ?ip?.buscar(b),
      };
      final restante = _quedan(limite, reloj);
      await Future.wait([
        for (final MapEntry(key: b, value: g) in candidatas.entries)
          () async {
            final f = fuente.obtener(g);
            unawaited(f.then((_) {}, onError: (_) {})); // si vence el tope, sigue sola
            try {
              personales[b] = await f.timeout(restante);
            } on PersonalFailure catch (e) {
              fallosPersonal[b] = e.mensaje;
            } on TimeoutException {
              fallosPersonal[b] = 'tiempo_agotado';
            } catch (e) {
              fallosPersonal[b] = '$e';
            }
          }(),
      ]);
    }

    IndiceCorpus? indice;
    try {
      indice = await _corpus.obtenerIndice().timeout(_quedan(limite, reloj));
    } catch (_) {
      indice = null;
    }
    final etiqueta = indice?.etiqueta ?? '';

    final registros = <String, RegistroGlosa>{};
    final porBase = <String, List<ArchivoCorpus>>{};
    final envios = <EnvioGz>[];
    final claves = <String, String>{};
    for (final b in bases) {
      final x = assets[b];
      if (x != null) {
        final r = registros[b] = RegistroGlosa(
            frase: _frase, glosa: b, origen: OrigenGlosa.asset, indice: 'asset')
          ..archivos = 1
          ..bytes = x.bytes
          ..descargaMs = x.duracion.inMilliseconds;
        final clave = 'asset|$b|${x.hash}';
        if (_enUnity.contains(clave)) {
          r.motivo = 'en_unity';
        } else {
          envios.add(EnvioGz(nombre: b, ruta: x.ruta, clave: clave));
          r.pendientesGz[b] = clave;
          r.enviados++;
        }
        continue;
      }
      final p = personales[b];
      if (p != null) {
        final r = registros[b] = RegistroGlosa(
            frase: _frase, glosa: b, origen: OrigenGlosa.personal, indice: 'personal')
          ..clavePersonal = p.clave
          ..archivos = 1
          ..bytes = p.bytes
          ..descargaMs = p.duracion.inMilliseconds;
        claves[p.clave] = b;
        final clave = 'personal|${p.clave}';
        if (_enUnity.contains(clave)) {
          r.motivo = 'en_unity';
        } else {
          r.motivo = p.deCache ? 'cache' : 'red';
          envios.add(EnvioGz(nombre: p.clave, ruta: p.ruta, clave: clave));
          r.pendientesGz[p.clave] = clave;
          r.enviados++;
        }
        if (IndiceCorpus.claveBase(p.glosa.nombre) != b) _anotar(r, 'nombre=${p.glosa.nombre}');
        continue;
      }
      final r = registros[b] = RegistroGlosa(
          frase: _frase, glosa: b, origen: OrigenGlosa.resources, indice: etiqueta);
      final lista = indice?.archivosDe(b);
      if (lista == null || lista.isEmpty) {
        r.motivo = indice == null ? 'sin_indice' : 'no_en_indice';
        continue;
      }
      final ordenada = [...lista]
        ..sort((x, y) => x.nombre.length != y.nombre.length
            ? x.nombre.length - y.nombre.length
            : x.nombre.compareTo(y.nombre));
      r
        ..archivos = ordenada.length
        ..bytes = ordenada.fold(0, (t, a) => t + a.bytes);
      if (ordenada.every((a) => _enUnity.contains(_clave(a)))) {
        r.origen = OrigenGlosa.unity;
        continue;
      }
      porBase[b] = ordenada;
    }

    // Descargas con tope de tiempo.
    final pendientes = <ArchivoCorpus>[];
    for (final lista in porBase.values) {
      for (final a in lista) {
        if (!_enUnity.contains(_clave(a)) && !pendientes.any((p) => p.objeto == a.objeto)) {
          pendientes.add(a);
        }
      }
    }
    final listos = <String, ArchivoLocal>{};
    final fallos = <String, String>{};
    final protegidos = {for (final a in pendientes) a.nombre};
    var siguiente = 0;
    Future<void> trabajador() async {
      while (siguiente < pendientes.length) {
        final a = pendientes[siguiente++];
        try {
          listos[a.objeto] = await _corpus.obtenerArchivo(a, protegidos: protegidos);
        } on CorpusFailure catch (e) {
          fallos[a.objeto] = e.mensaje;
        } catch (e) {
          fallos[a.objeto] = '$e';
        }
      }
    }

    var agotado = false;
    if (pendientes.isNotEmpty) {
      final restante = limite - reloj.elapsed;
      final trabajo = Future.wait([
        for (var w = 0; w < _corpus.concurrencia && w < pendientes.length; w++) trabajador(),
      ]);
      try {
        if (restante <= Duration.zero) throw TimeoutException('sin tiempo');
        await trabajo.timeout(restante);
      } on TimeoutException {
        agotado = true;
        unawaited(trabajo.catchError((_) => <void>[])); // termina en segundo plano
      }
    }

    final resources = await _basesResources();
    for (final MapEntry(key: b, value: lista) in porBase.entries) {
      final r = registros[b]!;
      final faltan = [
        for (final a in lista)
          if (!_enUnity.contains(_clave(a)) && !listos.containsKey(a.objeto)) a,
      ];
      if (faltan.isNotEmpty) {
        final fallo = faltan.map((a) => fallos[a.objeto]).whereType<String>().firstOrNull;
        final motivo = fallo ?? (agotado ? 'tiempo_agotado' : 'no_descargada');
        final llegaron = lista.any((a) => listos.containsKey(a.objeto));
        if (resources == null || resources.contains(b) || !llegaron) {
          r.motivo = motivo; // todo o nada
          continue;
        }
        r.motivo = 'parcial ${lista.length - faltan.length}/${lista.length}: $motivo';
      }
      var red = false;
      var maxMs = 0;
      for (final a in lista) {
        final l = listos[a.objeto];
        if (l == null) continue; // ya estaba en Unity o no llegó (parcial)
        red |= !l.deCache;
        if (l.duracion.inMilliseconds > maxMs) maxMs = l.duracion.inMilliseconds;
        envios.add(EnvioGz(nombre: a.nombre, ruta: l.ruta, clave: _clave(a)));
        r.pendientesGz[a.nombre] = _clave(a);
        r.enviados++;
      }
      r
        ..origen = red ? OrigenGlosa.red : OrigenGlosa.cache
        ..descargaMs = maxMs;
    }

    // Para el artículo: distinguir "Unity la toma del APK" de "no hay seña".
    if (resources != null) {
      for (final b in bases) {
        final r = registros[b]!;
        if (r.origen == OrigenGlosa.resources && !resources.contains(b)) {
          r.motivo = '${r.motivo};sin_resources';
        }
      }
    }

    for (final MapEntry(key: b, value: fallo) in fallosAsset.entries) {
      _anotar(registros[b]!, 'asset_fallo:$fallo');
    }
    for (final MapEntry(key: b, value: fallo) in fallosPersonal.entries) {
      _anotar(registros[b]!, 'personal_fallo:$fallo');
    }

    final tokensUnity = <String>[];
    for (final t in tokens) {
      final p = t.toUpperCase().startsWith('LETRA:') ? null : personales[IndiceCorpus.claveBase(t)];
      tokensUnity.add(p?.clave ?? t);
    }

    _enCurso = [for (final b in bases) registros[b]!];
    _tEnvio = null;
    return ResolucionFrase(
      envios: envios,
      tokens: tokensUnity,
      claves: claves,
      registros: _enCurso,
      duracion: _reloj().difference(inicio),
      tiempoAgotado: agotado,
    );
  }

  /// La frase se acaba de enviar a Unity: desde aquí se mide hasta cada inicio.
  void marcarEnvio() => _tEnvio = _reloj();

  /// Mensajes de Unity: tiempos y errores de `VITA_GLOSA_GZ`, inicio de cada glosa,
  /// fin de la frase y reinicio de la escena.
  void mensajeUnity(String mensaje) {
    final gz = UnityProtocolo.leerTimingGz(mensaje);
    if (gz != null) {
      final r = _conPendiente(gz.archivo);
      if (r == null) return;
      if (gz.base == null) {
        // Unity la leyó pero no la registró (STUB o sin clave): sigue pendiente.
        _anotar(r, 'gz_sin_registro:${gz.archivo}');
        return;
      }
      // Confirma la entrega: desde aquí Unity tiene esa versión.
      _enUnity.add(r.pendientesGz.remove(gz.archivo)!);
      r
        ..gunzipMs += gz.gunzipMs
        ..parseMs += gz.parseMs;
      return;
    }
    final error = UnityProtocolo.leerErrorGz(mensaje);
    if (error != null) {
      final r = _conPendiente(error.archivo);
      if (r != null) _anotar(r, 'gz_error:${error.archivo}:${error.causa}');
      return;
    }
    if (mensaje.startsWith(UnityProtocolo.prefijoGlosaStart)) {
      final t0 = _tEnvio;
      if (t0 == null) return;
      final glosa = mensaje.substring(UnityProtocolo.prefijoGlosaStart.length).trim().toUpperCase();
      for (final r in _enCurso) {
        if ((r.glosa == glosa || r.clavePersonal == glosa) && r.hastaInicioMs == null) {
          r.hastaInicioMs = _reloj().difference(t0).inMilliseconds;
          break;
        }
      }
      return;
    }
    if (mensaje == UnityProtocolo.animacionTerminada) {
      unawaited(_volcar());
    } else if (mensaje == UnityProtocolo.unityListo) {
      unityReiniciado();
    }
  }

  /// El registro de la frase en curso que espera la traza de [archivo].
  RegistroGlosa? _conPendiente(String archivo) =>
      _enCurso.where((r) => r.pendientesGz.containsKey(archivo)).firstOrNull;

  static void _anotar(RegistroGlosa r, String texto) =>
      r.motivo = r.motivo.isEmpty ? texto : '${r.motivo};$texto';

  Future<void> _volcar() async {
    if (_enCurso.isEmpty) return;
    for (final r in _enCurso) {
      if (r.pendientesGz.isEmpty) continue;
      _anotar(r, 'previsto=${r.origen.csv} gz=${r.enviados - r.pendientesGz.length}/${r.enviados}');
      r.origen = OrigenGlosa.sinConfirmar;
    }
    final fecha = _reloj();
    final lineas = [for (final r in _enCurso) r.aCsv(fecha)];
    _enCurso = [];
    for (final l in lineas) {
      debugPrint('[VITA-GLOSA] $l');
    }
    try {
      await _escritor(lineas);
    } catch (e) {
      debugPrint('[VITA-GLOSA] no se pudieron guardar las mediciones: $e');
    }
  }
}

/// Lista de `Resources/JSON_VITA` que genera el export de Unity (cambio 4d).
const String rutaListaResources = 'assets/unity/resources_glosas.json';

/// Lee [rutaListaResources] (`{"archivos": ["BANCO", "BANCO_VAR02", …]}`) y
/// la reduce a glosas base. Null si el APK no la trae.
Future<Set<String>?> cargarGlosasResources() async {
  try {
    final json = jsonDecode(await rootBundle.loadString(rutaListaResources));
    final archivos = (json as Map<String, dynamic>)['archivos'] as List<dynamic>;
    return {for (final a in archivos) IndiceCorpus.claveBase(a as String)};
  } catch (_) {
    return null;
  }
}

Future<void> _colaEscritura = Future.value();

/// Agrega las líneas a `mediciones_glosas.csv`, en la carpeta externa de la
/// app (`Android/data/{id}/files`): se saca con `adb pull` sin depurar la app.
Future<void> escribirMedicionesCsv(List<String> lineas) {
  final hecho = _colaEscritura.then((_) async {
    final dir = await getExternalStorageDirectory() ?? await getApplicationDocumentsDirectory();
    final f = File('${dir.path}${Platform.pathSeparator}mediciones_glosas.csv');
    final nuevo = !await f.exists();
    await f.writeAsString(
      '${nuevo ? '${RegistroGlosa.cabeceraCsv}\n' : ''}${lineas.join('\n')}\n',
      mode: FileMode.append,
      flush: true,
    );
  });
  _colaEscritura = hecho.catchError((_) {});
  return hecho;
}
