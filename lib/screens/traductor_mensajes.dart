import 'dart:io';

import 'package:http/http.dart' as http;

/// Textos que la pantalla del traductor muestra al usuario y su lógica.
abstract final class TraductorMensajes {
  static const String sinSenas = 'Esta frase no tiene señas para mostrar';
  static const String sinConexion =
      'Sin conexión. Revisa tu internet e inténtalo de nuevo';
  static const String despertando = 'Despertando el servidor, un momento…';
  static const String conectando = 'Conectando…';

  /// Mientras se descargan las señas del corpus en línea (hasta 8 s).
  static const String cargandoSenas = 'Cargando señas…';

  /// 503 de Render: el servidor gratuito está arrancando o no pudo despertar.
  static const String servidorIniciando =
      'El servidor está iniciando, intenta en un minuto';
  static const String errorGenerico =
      'No se pudo traducir la frase. Inténtalo de nuevo.';

  /// Si /traducir tarda más que esto, se avisa de que el servidor está
  /// despertando (Render gratuito tarda ~30 s en frío).
  static const Duration esperaDespertar = Duration(seconds: 3);

  /// Mensaje para una excepción de la petición al PLN. Los fallos de red
  /// (sin internet, DNS, TLS) se muestran como "Sin conexión"; `package:http`
  /// envuelve los `SocketException` en `ClientException`.
  static String errorDePeticion(Object e) {
    if (e is SocketException ||
        e is HandshakeException ||
        e is http.ClientException) {
      return sinConexion;
    }
    return errorGenerico;
  }

  /// Mensaje para una respuesta del PLN distinta de 200.
  static String errorDeEstado(int codigo) =>
      codigo == 503 ? servidorIniciando : 'Error del servidor ($codigo).';

  /// Texto del botón de velocidad, con coma decimal: 0,5× · 0,75× · 1× · 1,25×.
  static String velocidad(double v) {
    var s = v.toStringAsFixed(2);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    return '${s.replaceAll('.', ',')}×';
  }

  /// Signo que acompaña a las glosas según `tipo_frase` del PLN, o null para
  /// las afirmaciones y valores desconocidos.
  static String? marcaTipoFrase(String? tipoFrase) => switch (tipoFrase) {
        'pregunta_si_no' || 'pregunta_wh' => '?',
        'exclamacion' => '!',
        _ => null,
      };
}
