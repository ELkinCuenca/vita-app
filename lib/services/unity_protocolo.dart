/// Mensajes entre Flutter y Unity para reproducir glosas descargadas.
///
/// Flutter → Unity, con `sendToUnity(objetoUnity, metodoMensaje, …)`:
///
/// * `VITA_GLOSA_GZ:{nombre}:{ruta}` entrega una variante: la ruta de su
///   `.json.gz` en la caché de la app, que Unity descomprime (U3,
///   `TraductorAPI.RecibirGlosaGz`). `{nombre}` es el archivo sin `.json.gz`
///   (`MAS_VAR02`): Unity indexa las variantes por ese nombre, así que reenviar
///   el mismo archivo lo reemplaza. La ruta puede tener `:`; el receptor separa
///   solo por el primero.
/// * `VITA_PLAY:{csv}` pide reproducir. Los tokens son los mismos que hoy
///   recibe `RecibirGlosasDesdeFlutter` (`BANCO`, `LETRA:A`…).
///
/// Unity → Flutter:
///
/// * `VITA_READY` responde a `VITA_PLAY` cuando todo está registrado.
/// * `VITA_GLOSA_START:{glosa}` y `VITA_ANIMATION_DONE`, sin cambios.
/// * `UNITY_READY` al arrancar la escena, y las trazas `[VITA-TIMING]`, entre
///   ellas `[VITA-TIMING] GZ {archivo} base={glosa} gunzip={n}ms parse={n}ms`.
library;

abstract final class UnityProtocolo {
  static const String objetoUnity = 'TraductorAPI';
  static const String metodoMensaje = 'RecibirMensaje';

  static const String prefijoGlosaGz = 'VITA_GLOSA_GZ:';
  static const String prefijoPlay = 'VITA_PLAY:';
  static const String prefijoGlosaStart = 'VITA_GLOSA_START:';
  static const String prefijoTiming = '[VITA-TIMING]';
  static const String glosasListas = 'VITA_READY';
  static const String animacionTerminada = 'VITA_ANIMATION_DONE';
  static const String unityListo = 'UNITY_READY';

  static final RegExp _nombreValido = RegExp(r'^[A-Za-z0-9_]+$');

  /// `VITA_GLOSA_GZ:{nombre}:{ruta}`.
  ///
  /// El nombre no puede contener `:`, porque el receptor separa por el
  /// primero; la ruta sí puede.
  static String glosaGz(String nombre, String ruta) {
    if (!_nombreValido.hasMatch(nombre)) {
      throw ArgumentError.value(
          nombre, 'nombre', 'solo letras, dígitos y guion bajo');
    }
    if (ruta.trim().isEmpty) throw ArgumentError.value(ruta, 'ruta', 'vacía');
    return '$prefijoGlosaGz$nombre:$ruta';
  }

  /// `VITA_PLAY:{csv}`.
  static String play(List<String> tokens) {
    if (tokens.isEmpty) {
      throw ArgumentError.value(tokens, 'tokens', 'lista vacía');
    }
    for (final t in tokens) {
      if (t.trim().isEmpty || t.contains(',')) {
        throw ArgumentError.value(t, 'tokens', 'token vacío o con coma');
      }
    }
    return '$prefijoPlay${tokens.join(',')}';
  }

  /// Separa un `VITA_GLOSA_GZ` como lo hace Unity: por el primer `:` después
  /// del prefijo, nunca con un split general. Devuelve null si no lo es.
  static ({String nombre, String ruta})? leerGlosaGz(String mensaje) {
    if (!mensaje.startsWith(prefijoGlosaGz)) return null;
    final inicio = prefijoGlosaGz.length;
    final sep = mensaje.indexOf(':', inicio);
    if (sep <= inicio || sep == mensaje.length - 1) return null;
    return (
      nombre: mensaje.substring(inicio, sep),
      ruta: mensaje.substring(sep + 1),
    );
  }

  static final RegExp _timingGz = RegExp(
      r'^\[VITA-TIMING\] GZ (\S+) base=(\S+) gunzip=(\d+)ms parse=(\d+)ms');

  /// Traza de Unity al registrar un `VITA_GLOSA_GZ`. Null si no lo es.
  static ({String archivo, String? base, int gunzipMs, int parseMs})? leerTimingGz(
      String mensaje) {
    final m = _timingGz.firstMatch(mensaje);
    if (m == null) return null;
    final base = m.group(2)!;
    return (
      archivo: m.group(1)!,
      base: base == '-' ? null : base.toUpperCase(),
      gunzipMs: int.parse(m.group(3)!),
      parseMs: int.parse(m.group(4)!),
    );
  }

  static const String prefijoErrorGz = 'VITA_ERROR:GZ:';

  /// `VITA_ERROR:GZ:{archivo}:{causa}` de `TraductorAPI.RecibirGlosaGz`. La
  /// causa puede tener `:` (`gzip:IOException`) y el archivo puede venir vacío
  /// (`formato`). Null si no lo es.
  static ({String archivo, String causa})? leerErrorGz(String mensaje) {
    if (!mensaje.startsWith(prefijoErrorGz)) return null;
    final resto = mensaje.substring(prefijoErrorGz.length);
    final sep = resto.indexOf(':');
    if (sep < 0) return (archivo: resto.trim(), causa: '');
    return (archivo: resto.substring(0, sep).trim(), causa: resto.substring(sep + 1).trim());
  }

  /// Clasifica un mensaje recibido de Unity.
  static MensajeUnity parsear(String mensaje) {
    if (mensaje == glosasListas) return const GlosasListas();
    if (mensaje == animacionTerminada) return const AnimacionTerminada();
    if (mensaje == unityListo) return const UnityListo();
    if (mensaje.startsWith(prefijoGlosaStart)) {
      final glosa =
          mensaje.substring(prefijoGlosaStart.length).trim().toUpperCase();
      if (glosa.isNotEmpty) return GlosaIniciada(glosa);
    }
    if (mensaje.startsWith(prefijoTiming)) return TrazaTiempo(mensaje);
    return MensajeDesconocido(mensaje);
  }
}

sealed class MensajeUnity {
  const MensajeUnity();
}

/// `VITA_READY`: Unity registró todo y va a empezar a animar.
final class GlosasListas extends MensajeUnity {
  const GlosasListas();
}

/// `VITA_GLOSA_START:{glosa}`, con la glosa ya en mayúsculas.
final class GlosaIniciada extends MensajeUnity {
  const GlosaIniciada(this.glosa);
  final String glosa;
}

/// `VITA_ANIMATION_DONE`.
final class AnimacionTerminada extends MensajeUnity {
  const AnimacionTerminada();
}

/// `UNITY_READY`.
final class UnityListo extends MensajeUnity {
  const UnityListo();
}

/// Línea `[VITA-TIMING] …` completa.
final class TrazaTiempo extends MensajeUnity {
  const TrazaTiempo(this.texto);
  final String texto;
}

final class MensajeDesconocido extends MensajeUnity {
  const MensajeDesconocido(this.texto);
  final String texto;
}
