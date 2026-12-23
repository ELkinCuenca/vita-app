import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/glosa_usuario.dart';

/// Error de la capa de glosas, ya traducido a un mensaje mostrable.
class GlosaFailure implements Exception {
  const GlosaFailure(this.mensaje);
  final String mensaje;

  @override
  String toString() => mensaje;
}

/// CRUD de las glosas personales del usuario.
///
/// Los archivos viven en el bucket privado `usuarios`, bajo `{uid}/glosas/`.
/// La ruta de cada objeto se guarda en la columna `storage_path`, así que la
/// fila es la fuente de verdad y nunca hace falta derivarla del nombre.
class GlosasService {
  GlosasService({SupabaseClient? client}) : _clientOverride = client;

  final SupabaseClient? _clientOverride;

  SupabaseClient get _client => _clientOverride ?? Supabase.instance.client;

  static const String _tabla = 'glosas_usuario';

  static const String _columnas =
      'id, usuario_id, nombre, estado, storage_path, storage_video_path, '
      'calidad, n_frames, creado_en, actualizado_en, notas_usuario, '
      'mensajes, procesado_en, json_sha256';

  /// 5 MB, el mismo tope que el bucket del corpus oficial.
  static const int maxBytesJson = 5 * 1024 * 1024;

  /// 50 MB, el tope por archivo del plan gratuito de Supabase.
  static const int maxBytesVideo = 50 * 1024 * 1024;

  static const Duration _vigenciaUrlFirmada = Duration(hours: 1);

  String get _uid {
    final id = _client.auth.currentUser?.id;
    if (id == null) {
      throw const GlosaFailure('Tu sesión expiró. Inicia sesión de nuevo.');
    }
    return id;
  }

  // ── Lectura ──────────────────────────────────────────────────────

  /// Glosas activas en cualquier estado del procesador (también las que se
  /// están procesando o se rechazaron), salvo las canceladas por el worker.
  Future<List<GlosaUsuario>> listarGlosas() async {
    try {
      final filas = await _client
          .from(_tabla)
          .select(_columnas)
          .eq('usuario_id', _uid)
          .neq('estado', GlosaUsuario.estadoCancelado)
          .isFilter('eliminado_en', null)
          .order('creado_en', ascending: false);

      return (filas as List)
          .cast<Map<String, dynamic>>()
          .map(GlosaUsuario.fromJson)
          .toList();
    } on GlosaFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw GlosaFailure(_traducirPostgrest(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  /// Glosas que el avatar puede usar: en estado `listo` y sin borrar. Las
  /// demás (en proceso, rechazadas, con error) no tienen un JSON utilizable.
  Future<List<GlosaUsuario>> listarListas() async {
    try {
      final filas = await _client
          .from(_tabla)
          .select(_columnas)
          .eq('usuario_id', _uid)
          .eq('estado', GlosaUsuario.estadoListo)
          .isFilter('eliminado_en', null);

      return (filas as List)
          .cast<Map<String, dynamic>>()
          .map(GlosaUsuario.fromJson)
          .toList();
    } on GlosaFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw GlosaFailure(_traducirPostgrest(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  /// Bytes del JSON de una glosa, con la sesión del usuario (el bucket es
  /// privado). Usa la ruta guardada en la fila.
  Future<List<int>> descargarJson(GlosaUsuario glosa) async {
    try {
      return await _client.storage.from(GlosaUsuario.bucket).download(glosa.rutaEfectiva);
    } on StorageException catch (e) {
      throw GlosaFailure(e.message.toLowerCase().contains('not found')
          ? 'No se encontró el archivo de la glosa.'
          : 'No se pudo descargar el archivo de la glosa.');
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  /// URL temporal (1 hora) para descargar el JSON de una glosa.
  ///
  /// Usa la ruta guardada en la fila; si es una fila anterior a la columna
  /// `storage_path`, cae a la ruta convencional.
  Future<String> getUrlGlosa(GlosaUsuario glosa) async {
    try {
      return await _client.storage.from(GlosaUsuario.bucket).createSignedUrl(
            glosa.rutaEfectiva,
            _vigenciaUrlFirmada.inSeconds,
          );
    } on StorageException catch (e) {
      throw GlosaFailure(_traducirStorage(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  // ── Alta ─────────────────────────────────────────────────────────

  /// Sube el JSON y registra la glosa.
  ///
  /// Si la inserción en la tabla falla, borra el archivo recién subido para
  /// no dejar huérfanos en el bucket.
  Future<GlosaUsuario> crearGlosa({
    required String nombre,
    required String rutaJsonLocal,
  }) async {
    final limpio = nombre.trim();
    final motivo = GlosaUsuario.validarNombre(limpio);
    if (motivo != null) throw GlosaFailure(motivo);

    final archivo = File(rutaJsonLocal);
    if (!await archivo.exists()) {
      throw const GlosaFailure('No se encontró el archivo seleccionado.');
    }

    final bytes = await archivo.length();
    if (bytes > maxBytesJson) {
      final mb = (bytes / 1024 / 1024).toStringAsFixed(1);
      throw GlosaFailure(
          'El archivo pesa $mb MB y el máximo son 5 MB.');
    }
    if (bytes == 0) {
      throw const GlosaFailure('El archivo está vacío.');
    }

    final contenido = await archivo.readAsString();
    final nFrames = _contarFrames(contenido);
    if (nFrames == null) {
      throw const GlosaFailure(
          'El archivo no es un JSON de glosa válido: no tiene "frames".');
    }

    final uid = _uid;
    final ocupado = await _nombreOcupado(limpio, uid: uid);
    if (ocupado != null) throw GlosaFailure(ocupado);

    final ruta = GlosaUsuario.rutaPara(uid, limpio);

    try {
      await _client.storage.from(GlosaUsuario.bucket).upload(
            ruta,
            archivo,
            fileOptions: const FileOptions(
              contentType: 'application/json',
              upsert: false,
            ),
          );
    } on StorageException catch (e) {
      throw GlosaFailure(_traducirStorage(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }

    try {
      final fila = await _client
          .from(_tabla)
          .insert(GlosaUsuario(
            id: '',
            usuarioId: uid,
            nombre: limpio,
            estado: GlosaUsuario.estadoListo,
            storagePath: ruta,
            nFrames: nFrames,
            calidad: _leerCalidad(contenido),
          ).toInsertJson())
          .select(_columnas)
          .single();

      return GlosaUsuario.fromJson(fila);
    } catch (e) {
      // Compensación: el archivo ya subió pero la fila no entró.
      await _borrarSilencioso(ruta);
      if (e is PostgrestException) throw GlosaFailure(_traducirPostgrest(e));
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  /// Sube un video grabado con la cámara y lo deja en la cola del procesador.
  ///
  /// El video va a `{uid}/videos/{id}.mp4` y la fila se inserta con
  /// `storage_video_path`: el trigger de la tabla la deja en `pendiente`, sin
  /// calidad, y `worker_local.py` la procesa. `storage_path` ya apunta a donde
  /// el worker dejará el JSON. Si la fila no entra, se borra el video.
  Future<GlosaUsuario> subirVideo({
    required String nombre,
    required String rutaVideoLocal,
  }) async {
    final limpio = nombre.trim();
    final motivo = GlosaUsuario.validarNombre(limpio);
    if (motivo != null) throw GlosaFailure(motivo);

    final archivo = File(rutaVideoLocal);
    if (!await archivo.exists()) {
      throw const GlosaFailure('No se encontró el video grabado.');
    }
    final bytes = await archivo.length();
    if (bytes == 0) throw const GlosaFailure('El video está vacío.');
    if (bytes > maxBytesVideo) {
      final mb = (bytes / 1024 / 1024).toStringAsFixed(1);
      throw GlosaFailure('El video pesa $mb MB y el máximo son 50 MB.');
    }

    final uid = _uid;
    final ocupado = await _nombreOcupado(limpio, uid: uid);
    if (ocupado != null) throw GlosaFailure(ocupado);

    final rutaVideo = GlosaUsuario.rutaVideoPara(uid, _idAleatorio());
    try {
      await _client.storage.from(GlosaUsuario.bucket).upload(
            rutaVideo,
            archivo,
            fileOptions: const FileOptions(
              contentType: 'video/mp4',
              upsert: false,
            ),
          );
    } on StorageException catch (e) {
      throw GlosaFailure(_traducirStorage(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }

    try {
      final fila = await _client
          .from(_tabla)
          .insert(GlosaUsuario(
            id: '',
            usuarioId: uid,
            nombre: limpio,
            estado: GlosaUsuario.estadoPendiente,
            storagePath: GlosaUsuario.rutaPara(uid, limpio),
            storageVideoPath: rutaVideo,
          ).toInsertJson())
          .select(_columnas)
          .single();
      return GlosaUsuario.fromJson(fila);
    } catch (e) {
      await _borrarSilencioso(rutaVideo);
      if (e is PostgrestException) throw GlosaFailure(_traducirPostgrest(e));
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  // ── Renombrado ───────────────────────────────────────────────────

  /// Cambia el nombre, mueve el objeto en Storage y guarda la nueva ruta.
  ///
  /// Comprueba antes si el objeto existe, porque Storage enmascara los fallos
  /// de permisos como 404: sin esa comprobación, un move rechazado por las
  /// políticas del bucket parecía "el archivo no estaba" y la fila se
  /// actualizaba igual, dejando storage_path apuntando a la nada.
  /// Si el objeto existe y el move falla, se aborta sin tocar la base.
  Future<GlosaUsuario> renombrarGlosa(String id, String nuevoNombre) async {
    final limpio = nuevoNombre.trim();
    final motivo = GlosaUsuario.validarNombre(limpio);
    if (motivo != null) throw GlosaFailure(motivo);

    final uid = _uid;
    final actual = await _obtener(id);
    if (actual == null) {
      throw const GlosaFailure('La glosa ya no existe.');
    }
    if (actual.nombre == limpio) return actual;

    final ocupado = await _nombreOcupado(limpio, uid: uid, excluyendoId: id);
    if (ocupado != null) throw GlosaFailure(ocupado);

    final rutaVieja = actual.rutaEfectiva;
    final rutaNueva = GlosaUsuario.rutaPara(uid, limpio);
    final origenExiste = await _existeObjeto(rutaVieja);

    if (origenExiste) {
      try {
        await _client.storage
            .from(GlosaUsuario.bucket)
            .move(rutaVieja, rutaNueva);
      } on StorageException catch (e) {
        throw GlosaFailure(
            'No se pudo mover el archivo en el servidor, así que no se '
            'renombró nada. ${_traducirStorage(e)}');
      } catch (e) {
        throw GlosaFailure(_traducirGenerico(e));
      }
    }
    // Si el objeto no está, la fila ya estaba huérfana: se actualiza igual y
    // storage_path queda apuntando a la ruta nueva, coherente con el nombre.

    try {
      final fila = await _client
          .from(_tabla)
          .update({'nombre': limpio, 'storage_path': rutaNueva})
          .eq('id', id)
          .eq('usuario_id', uid)
          .select(_columnas)
          .maybeSingle();
      if (fila == null) {
        throw const GlosaFailure(
            'El servidor rechazó el cambio de nombre. Revisa los permisos '
            'de la tabla.');
      }
      return GlosaUsuario.fromJson(fila);
    } on GlosaFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw GlosaFailure(_traducirPostgrest(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
  }

  // ── Baja lógica ──────────────────────────────────────────────────

  /// Marca la glosa como eliminada. El archivo permanece en Storage.
  ///
  /// Sin select(): PostgREST relería la fila para devolver la representación,
  /// y si alguna política de lectura filtra por `eliminado_en IS NULL`, la
  /// fila recién marcada deja de ser visible y la operación falla.
  ///
  /// A cambio se pierde el conteo de filas afectadas, así que el éxito se
  /// confirma releyendo: si la glosa ya no aparece entre las activas, quedó
  /// eliminada. Así no se repite el falso éxito de la primera versión.
  Future<void> eliminarGlosa(String id) async {
    final uid = _uid;
    try {
      await _client
          .from(_tabla)
          .update({'eliminado_en': DateTime.now().toUtc().toIso8601String()})
          .eq('id', id)
          .eq('usuario_id', uid);
    } on PostgrestException catch (e) {
      throw GlosaFailure(_traducirPostgrest(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }

    // Verificación: la fila no debe seguir visible entre las activas.
    try {
      final restante = await _client
          .from(_tabla)
          .select('id')
          .eq('id', id)
          .eq('usuario_id', uid)
          .isFilter('eliminado_en', null)
          .maybeSingle();
      if (restante != null) {
        throw const GlosaFailure(
            'El servidor aceptó la petición pero la glosa sigue activa. '
            'Revisa las políticas de la tabla.');
      }
    } on GlosaFailure {
      rethrow;
    } catch (_) {
      // Si la verificación no se puede hacer, no se invalida el borrado.
    }
  }

  /// Borra de verdad una glosa rechazada o con error, y su video si quedó.
  ///
  /// El borrado lógico no libera el nombre (la restricción de nombres cuenta
  /// también las borradas), así que "Grabar de nuevo" con el mismo nombre
  /// necesita quitar la fila. Solo para glosas fallidas: nunca tienen JSON
  /// propio que perder. La política `glosas_usuario_delete` lo permite.
  Future<void> borrarFallida(GlosaUsuario glosa) async {
    if (!glosa.fallida) {
      throw const GlosaFailure('Solo se pueden descartar las glosas que no se pudieron usar.');
    }
    final uid = _uid;
    try {
      final borradas = await _client
          .from(_tabla)
          .delete()
          .eq('id', glosa.id)
          .eq('usuario_id', uid)
          // El estado se filtra también en el servidor: la copia de la lista
          // puede estar desactualizada.
          .inFilter('estado', const [GlosaUsuario.estadoRechazado, GlosaUsuario.estadoError])
          .select('id');
      if ((borradas as List).isEmpty) {
        throw const GlosaFailure(
            'No se descartó: la glosa ya no existe o ya no está rechazada. '
            'Desliza hacia abajo para actualizar la lista.');
      }
    } on GlosaFailure {
      rethrow;
    } on PostgrestException catch (e) {
      throw GlosaFailure(_traducirPostgrest(e));
    } catch (e) {
      throw GlosaFailure(_traducirGenerico(e));
    }
    final video = glosa.storageVideoPath;
    if (video != null && video.isNotEmpty) await _borrarSilencioso(video);
  }

  // ── Apoyo ────────────────────────────────────────────────────────

  Future<GlosaUsuario?> _obtener(String id) async {
    final fila = await _client
        .from(_tabla)
        .select(_columnas)
        .eq('id', id)
        .eq('usuario_id', _uid)
        .maybeSingle();
    return fila == null ? null : GlosaUsuario.fromJson(fila);
  }

  /// Motivo por el que el nombre no se puede usar, o null si está libre.
  ///
  /// Cuenta también las glosas borradas: la restricción `nombre_usuario_unique`
  /// de la tabla las incluye, y sin esto el alta fallaba con un error 23505.
  Future<String?> _nombreOcupado(
    String nombre, {
    required String uid,
    String? excluyendoId,
  }) async {
    var q = _client
        .from(_tabla)
        .select('id, eliminado_en')
        .eq('usuario_id', uid)
        .eq('nombre', nombre);
    if (excluyendoId != null) q = q.neq('id', excluyendoId);
    final filas = (await q.limit(1)) as List;
    if (filas.isEmpty) return null;
    final borrada = (filas.first as Map)['eliminado_en'] != null;
    return borrada
        ? 'Ya usaste el nombre "$nombre" en una glosa que borraste. Elige otro.'
        : 'Ya tienes una glosa llamada "$nombre".';
  }

  /// Identificador de 32 dígitos hexadecimales para el nombre del video.
  static String _idAleatorio() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// ¿Existe el objeto en el bucket? Se resuelve listando la carpeta en vez
  /// de pedir el objeto: así un fallo de permisos no se confunde con ausencia.
  Future<bool> _existeObjeto(String ruta) async {
    final corte = ruta.lastIndexOf('/');
    if (corte <= 0) return false;
    final carpeta = ruta.substring(0, corte);
    final archivo = ruta.substring(corte + 1);
    try {
      final objetos =
          await _client.storage.from(GlosaUsuario.bucket).list(path: carpeta);
      return objetos.any((o) => o.name == archivo);
    } catch (_) {
      return false;
    }
  }

  Future<void> _borrarSilencioso(String ruta) async {
    try {
      await _client.storage.from(GlosaUsuario.bucket).remove([ruta]);
    } catch (_) {}
  }

  /// Número de frames del JSON, o null si no tiene la forma esperada.
  static int? _contarFrames(String contenido) {
    try {
      final data = jsonDecode(contenido);
      if (data is! Map) return null;
      final frames = data['frames'];
      return frames is List ? frames.length : null;
    } catch (_) {
      return null;
    }
  }

  static String? _leerCalidad(String contenido) {
    try {
      final data = jsonDecode(contenido);
      if (data is! Map) return null;
      final meta = data['metadata'];
      if (meta is! Map) return null;
      final c = meta['calidad_unity'];
      return c is String ? c : null;
    } catch (_) {
      return null;
    }
  }

  // ── Traducción de errores ────────────────────────────────────────

  static String _traducirPostgrest(PostgrestException e) {
    final msg = e.message.toLowerCase();
    if (e.code == '23505' || msg.contains('duplicate key') || msg.contains('unique')) {
      return 'Ya tienes una glosa con ese nombre (también cuentan las que borraste). '
          'Elige otro.';
    }
    if (msg.contains('row-level security') || msg.contains('permission')) {
      return 'No tienes permiso para esta operación.';
    }
    if (msg.contains('violates check constraint')) {
      return 'Los datos de la glosa no cumplen el formato esperado.';
    }
    return 'No se pudo completar la operación. Inténtalo de nuevo.';
  }

  static String _traducirStorage(StorageException e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('already exists') || msg.contains('duplicate')) {
      return 'Quedó un archivo con ese nombre de una operación anterior que '
          'no terminó bien. Elimínalo desde Storage o usa otro nombre.';
    }
    if (msg.contains('not found')) {
      return 'No se encontró el archivo de la glosa.';
    }
    if (msg.contains('payload too large') || msg.contains('exceeded')) {
      return 'El archivo supera el tamaño permitido (5 MB).';
    }
    if (msg.contains('unauthorized') || msg.contains('forbidden')) {
      return 'No tienes permiso para subir este archivo.';
    }
    return 'No se pudo subir el archivo. Inténtalo de nuevo.';
  }

  static String _traducirGenerico(Object e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('socketexception') ||
        msg.contains('failed host lookup') ||
        msg.contains('network') ||
        msg.contains('connection')) {
      return 'Sin conexión a internet. Revisa tu red e inténtalo de nuevo.';
    }
    if (msg.contains('timeout')) {
      return 'La conexión tardó demasiado. Inténtalo de nuevo.';
    }
    return 'No se pudo completar la operación. Inténtalo de nuevo.';
  }
}
