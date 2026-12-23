/// Credenciales de Supabase inyectadas en tiempo de compilación.
///
/// Nunca se escriben en el código fuente: se pasan con
/// `--dart-define-from-file=env.json` (ver env.example.json).
/// La anon key es una clave publicable —viaja en el cliente por diseño y su
/// alcance lo limita RLS—, pero se mantiene fuera del repositorio igualmente.
abstract final class SupabaseConfig {
  static const String url = String.fromEnvironment('SUPABASE_URL');
  static const String anonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Bucket público de Storage con el corpus de glosas (`.json.gz`).
  static const String bucketCorpus =
      String.fromEnvironment('SUPABASE_BUCKET_CORPUS');

  static bool get isConfigured => url.isNotEmpty && anonKey.isNotEmpty;

  static const String faltanCredenciales =
      'Faltan las credenciales de Supabase.\n\n'
      'Ejecuta la app pasando el archivo de entorno:\n'
      '  flutter run --dart-define-from-file=env.json\n\n'
      'Si no tienes env.json, copia env.example.json y rellena los valores.';
}
