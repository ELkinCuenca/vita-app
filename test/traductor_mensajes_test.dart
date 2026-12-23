import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:vita_app/screens/traductor_mensajes.dart';

void main() {
  group('errorDePeticion', () {
    test('sin internet se muestra como "Sin conexión"', () {
      expect(TraductorMensajes.errorDePeticion(
              const SocketException('Failed host lookup')),
          TraductorMensajes.sinConexion);
      expect(
          TraductorMensajes.errorDePeticion(http.ClientException(
              'SocketException: Failed host lookup')),
          TraductorMensajes.sinConexion);
      expect(TraductorMensajes.errorDePeticion(
              const HandshakeException('TLS')),
          TraductorMensajes.sinConexion);
    });

    test('otros errores no muestran la excepción en crudo', () {
      final msg =
          TraductorMensajes.errorDePeticion(const FormatException('json'));
      expect(msg, TraductorMensajes.errorGenerico);
      expect(msg, isNot(contains('Exception')));
    });
  });

  test('velocidad: coma decimal y sin ceros sobrantes', () {
    expect(TraductorMensajes.velocidad(0.5), '0,5×');
    expect(TraductorMensajes.velocidad(0.75), '0,75×');
    expect(TraductorMensajes.velocidad(1.0), '1×');
    expect(TraductorMensajes.velocidad(1.25), '1,25×');
  });

  group('marcaTipoFrase', () {
    test('preguntas y exclamaciones', () {
      expect(TraductorMensajes.marcaTipoFrase('pregunta_si_no'), '?');
      expect(TraductorMensajes.marcaTipoFrase('pregunta_wh'), '?');
      expect(TraductorMensajes.marcaTipoFrase('exclamacion'), '!');
    });

    test('afirmación, ausente o desconocido: sin signo', () {
      expect(TraductorMensajes.marcaTipoFrase('afirmacion'), isNull);
      expect(TraductorMensajes.marcaTipoFrase(null), isNull);
      expect(TraductorMensajes.marcaTipoFrase('otro'), isNull);
    });
  });

  test('respuesta del PLN distinta de 200: 503 avisa que el servidor está iniciando', () {
    expect(TraductorMensajes.errorDeEstado(503),
        'El servidor está iniciando, intenta en un minuto');
    expect(TraductorMensajes.errorDeEstado(500), 'Error del servidor (500).');
  });
}
