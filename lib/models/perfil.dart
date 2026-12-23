/// Fila de la tabla `perfiles` de Supabase.
class Perfil {
  const Perfil({
    required this.id,
    required this.nombreDisplay,
    required this.rol,
    required this.idiomaApp,
    this.creadoEn,
  });

  final String id;
  final String nombreDisplay;
  final String rol;
  final String idiomaApp;
  final DateTime? creadoEn;

  static const String rolUsuario = 'usuario';
  static const String idiomaPorDefecto = 'es_EC';

  factory Perfil.fromJson(Map<String, dynamic> json) {
    final creado = json['creado_en'];
    return Perfil(
      id: json['id'] as String,
      nombreDisplay: (json['nombre_display'] as String?)?.trim() ?? '',
      rol: json['rol'] as String? ?? rolUsuario,
      idiomaApp: json['idioma_app'] as String? ?? idiomaPorDefecto,
      creadoEn: creado is String ? DateTime.tryParse(creado) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'nombre_display': nombreDisplay,
        'rol': rol,
        'idioma_app': idiomaApp,
        if (creadoEn != null) 'creado_en': creadoEn!.toIso8601String(),
      };

  /// Payload para crear el perfil: deja que la base de datos ponga `creado_en`.
  Map<String, dynamic> toInsertJson() => {
        'id': id,
        'nombre_display': nombreDisplay,
        'rol': rol,
        'idioma_app': idiomaApp,
      };

  Perfil copyWith({String? nombreDisplay, String? rol, String? idiomaApp}) =>
      Perfil(
        id: id,
        nombreDisplay: nombreDisplay ?? this.nombreDisplay,
        rol: rol ?? this.rol,
        idiomaApp: idiomaApp ?? this.idiomaApp,
        creadoEn: creadoEn,
      );

  /// Nombre a mostrar cuando el perfil aún no se ha cargado o viene vacío.
  String get displayOrFallback =>
      nombreDisplay.isNotEmpty ? nombreDisplay : 'Usuario';
}
