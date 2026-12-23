/// Opciones de compilación solo para el APK prototipo.
///
/// `VITA_SIN_LOGIN` (desactivado por defecto): la app no inicializa Supabase y
/// entra directo al traductor, sin login ni `AuthGuard`, y oculta "Mi cuenta".
/// Se activa con `--dart-define=VITA_SIN_LOGIN=true`. Nunca en el APK final.
///
/// `VITA_MEDICION` (desactivado por defecto): añade al logcat las marcas
/// `[VITA-MEDICION]` (envío y respuesta del PLN) para medir tiempos en el
/// teléfono. Solo escribe logs; no cambia nada más. Se activa con
/// `--dart-define=VITA_MEDICION=true`.
///
/// `VITA_DESARROLLADOR` (desactivado por defecto): muestra en "Mis glosas" la
/// opción "Subir archivo JSON", que en el APK de usuarios no está (solo se
/// graba con la cámara). En `flutter run` (debug) está siempre disponible. Se
/// activa con `--dart-define=VITA_DESARROLLADOR=true`.
abstract final class PrototipoConfig {
  static const bool sinLogin = bool.fromEnvironment('VITA_SIN_LOGIN');
  static const bool medicion = bool.fromEnvironment('VITA_MEDICION');
  static const bool desarrollador = bool.fromEnvironment('VITA_DESARROLLADOR');
}
