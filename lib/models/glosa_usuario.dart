/// Mensaje del procesador de video para el usuario (columna `mensajes`).
class MensajeVideo {
  const MensajeVideo({required this.codigo, required this.nivel, required this.texto});

  final String codigo;

  /// `error`, `aviso` o `info`.
  final String nivel;
  final String texto;

  factory MensajeVideo.fromJson(Map<String, dynamic> json) => MensajeVideo(
        codigo: json['codigo']?.toString() ?? '',
        nivel: json['nivel']?.toString() ?? 'info',
        texto: json['texto']?.toString() ?? '',
      );
}

/// Fila de la tabla `glosas_usuario` de Supabase.
///
/// `storagePath` es la ruta real del JSON dentro del bucket `usuarios`, tal
/// como quedó guardada en la fila. Se usa siempre esa y no una derivada del
/// nombre: así una glosa renombrada cuyo archivo no llegó a moverse sigue
/// siendo descargable.
///
/// Las glosas grabadas con la cámara pasan por el procesador de video
/// (`worker_local.py` de vita-pipeline): pendiente → procesando → listo,
/// rechazado o error. El worker escribe `calidad`, `mensajes` y `procesado_en`;
/// el usuario no puede escribir esas columnas.
class GlosaUsuario {
  const GlosaUsuario({
    required this.id,
    required this.usuarioId,
    required this.nombre,
    required this.estado,
    this.storagePath,
    this.storageVideoPath,
    this.calidad,
    this.nFrames,
    this.creadoEn,
    this.actualizadoEn,
    this.notasUsuario,
    this.tituloProcesado,
    this.mensajes = const [],
    this.procesadoEn,
    this.jsonSha256,
  });

  final String id;
  final String usuarioId;
  final String nombre;
  final String estado;

  /// Ruta del objeto en el bucket `usuarios`. Null solo en filas antiguas
  /// creadas antes de que existiera la columna.
  final String? storagePath;

  /// Ruta del video en el bucket mientras el worker no lo procese.
  final String? storageVideoPath;

  final String? calidad;
  final int? nFrames;
  final DateTime? creadoEn;
  final DateTime? actualizadoEn;
  final String? notasUsuario;

  /// Título y mensajes del procesador (columna `mensajes`).
  final String? tituloProcesado;
  final List<MensajeVideo> mensajes;
  final DateTime? procesadoEn;

  /// SHA-256 del JSON que subió el worker. Null en las glosas de "Subir JSON"
  /// (el trigger de alta no deja que el usuario lo fije).
  final String? jsonSha256;

  static const String estadoListo = 'listo';
  static const String estadoPendiente = 'pendiente';
  static const String estadoProcesando = 'procesando';
  static const String estadoRechazado = 'rechazado';
  static const String estadoError = 'error';
  static const String estadoCancelado = 'cancelado';
  static const String bucket = 'usuarios';

  /// El worker todavía no terminó con el video.
  bool get enProceso => estado == estadoPendiente || estado == estadoProcesando;

  /// El video no se pudo usar (rechazado o error técnico).
  bool get fallida => estado == estadoRechazado || estado == estadoError;

  /// Ruta efectiva: la guardada en la fila, o la convencional si la fila es
  /// anterior a la columna `storage_path`.
  String get rutaEfectiva =>
      (storagePath != null && storagePath!.isNotEmpty)
          ? storagePath!
          : rutaPara(usuarioId, nombre);

  /// Ruta canónica dentro del bucket `usuarios`. El bucket es privado y sus
  /// políticas acotan cada usuario a su carpeta, así que el UID va primero.
  static String rutaPara(String usuarioId, String nombre) =>
      '$usuarioId/glosas/$nombre.json';

  /// Ruta del video grabado. La política `usuarios_insert_propio` del bucket
  /// exige que el UID sea el primer segmento.
  static String rutaVideoPara(String usuarioId, String idVideo) =>
      '$usuarioId/videos/$idVideo.mp4';

  factory GlosaUsuario.fromJson(Map<String, dynamic> json) {
    DateTime? fecha(Object? v) => v is String ? DateTime.tryParse(v) : null;

    // mensajes = {"titulo": ..., "mensajes": [{codigo, nivel, texto}]}
    final m = json['mensajes'];
    final lista = m is Map ? m['mensajes'] : null;

    return GlosaUsuario(
      id: json['id'].toString(),
      usuarioId: json['usuario_id']?.toString() ?? '',
      nombre: json['nombre'] as String? ?? '',
      estado: json['estado'] as String? ?? estadoListo,
      storagePath: json['storage_path'] as String?,
      storageVideoPath: json['storage_video_path'] as String?,
      calidad: json['calidad'] as String?,
      nFrames: json['n_frames'] is int
          ? json['n_frames'] as int
          : int.tryParse('${json['n_frames']}'),
      creadoEn: fecha(json['creado_en']),
      actualizadoEn: fecha(json['actualizado_en']),
      notasUsuario: json['notas_usuario'] as String?,
      tituloProcesado: m is Map ? m['titulo']?.toString() : null,
      mensajes: lista is List
          ? lista
              .whereType<Map>()
              .map((e) => MensajeVideo.fromJson(e.cast<String, dynamic>()))
              .toList()
          : const [],
      procesadoEn: fecha(json['procesado_en']),
      jsonSha256: json['json_sha256'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'usuario_id': usuarioId,
        'nombre': nombre,
        'estado': estado,
        'storage_path': storagePath,
        'calidad': calidad,
        'n_frames': nFrames,
        'creado_en': creadoEn?.toIso8601String(),
        'actualizado_en': actualizadoEn?.toIso8601String(),
        'notas_usuario': notasUsuario,
      };

  /// Payload de alta: la base de datos pone id, fechas y usuario_id por
  /// defecto donde corresponda.
  Map<String, dynamic> toInsertJson() => {
        'usuario_id': usuarioId,
        'nombre': nombre,
        'estado': estado,
        if (storagePath != null) 'storage_path': storagePath,
        if (storageVideoPath != null) 'storage_video_path': storageVideoPath,
        if (calidad != null) 'calidad': calidad,
        if (nFrames != null) 'n_frames': nFrames,
        if (notasUsuario != null) 'notas_usuario': notasUsuario,
      };

  GlosaUsuario copyWith({
    String? nombre,
    String? estado,
    String? storagePath,
    String? calidad,
  }) =>
      GlosaUsuario(
        id: id,
        usuarioId: usuarioId,
        nombre: nombre ?? this.nombre,
        estado: estado ?? this.estado,
        storagePath: storagePath ?? this.storagePath,
        storageVideoPath: storageVideoPath,
        calidad: calidad ?? this.calidad,
        nFrames: nFrames,
        creadoEn: creadoEn,
        actualizadoEn: actualizadoEn,
        notasUsuario: notasUsuario,
        tituloProcesado: tituloProcesado,
        mensajes: mensajes,
        procesadoEn: procesadoEn,
        jsonSha256: jsonSha256,
      );

  // ── Validación de nombre ───────────────────────────────────────────

  /// Mismo formato que el corpus oficial: mayúsculas, dígitos y guión bajo.
  static final RegExp patronNombre = RegExp(r'^[A-Z0-9_]+$');

  static const int maxLongitudNombre = 60;

  /// Devuelve el motivo del rechazo, o null si el nombre es válido.
  static String? validarNombre(String? valor) {
    final v = (valor ?? '').trim();
    if (v.isEmpty) return 'Escribe un nombre para la glosa';
    if (v.length > maxLongitudNombre) {
      return 'Máximo $maxLongitudNombre caracteres';
    }
    if (!patronNombre.hasMatch(v)) {
      return 'Solo mayúsculas, números y guión bajo (ej. MI_GLOSA_1)';
    }
    return null;
  }

  /// Convierte un nombre de archivo en un candidato válido:
  /// "mi glosa-1.json" → "MI_GLOSA_1".
  static String sugerirNombre(String nombreArchivo) {
    var base = nombreArchivo;
    final punto = base.lastIndexOf('.');
    if (punto > 0) base = base.substring(0, punto);
    final limpio = base
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    return limpio.length > maxLongitudNombre
        ? limpio.substring(0, maxLongitudNombre)
        : limpio;
  }
}
