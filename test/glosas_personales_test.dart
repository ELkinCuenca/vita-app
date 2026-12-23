import 'package:flutter_test/flutter_test.dart';
import 'package:vita_app/models/glosa_usuario.dart';
import 'package:vita_app/services/cache_personales.dart';
import 'package:vita_app/services/glosas_personales.dart';
import 'package:vita_app/services/glosas_service.dart';

class _ServicioFalso extends GlosasService {
  List<GlosaUsuario> lista = [];
  bool sinRed = false;
  int pedidos = 0;

  @override
  Future<List<GlosaUsuario>> listarListas() async {
    pedidos++;
    if (sinRed) throw const GlosaFailure('Sin conexión a internet.');
    return lista;
  }
}

class _CacheFalsa extends CachePersonales {
  final List<List<String>> limpiezas = [];

  @override
  Future<void> limpiar(Iterable<GlosaUsuario> vigentes) async =>
      limpiezas.add([for (final g in vigentes) g.nombre]);
}

GlosaUsuario _g(String nombre,
        {String estado = GlosaUsuario.estadoListo, int dia = 1, String? id}) =>
    GlosaUsuario(
      id: id ?? nombre,
      usuarioId: 'u1',
      nombre: nombre,
      estado: estado,
      procesadoEn: DateTime.utc(2026, 10, dia),
    );

void main() {
  test('el token del PLN v2.12 (ANO) encuentra la personal escrita con NY', () {
    final i = IndicePersonal([_g('ANYO')]);
    expect(i.buscar('ANO')?.nombre, 'ANYO');
    expect(i.buscar('ANYO')?.nombre, 'ANYO');
  });

  test('y al revés: el token NY encuentra la personal escrita con N', () {
    final i = IndicePersonal([_g('BANO')]);
    expect(i.buscar('BANYO')?.nombre, 'BANO');
  });

  test('la clave exacta gana a la equivalente', () {
    final i = IndicePersonal([_g('ANO', dia: 1), _g('ANYO', dia: 5)]);
    expect(i.buscar('ANO')?.nombre, 'ANO');
    expect(i.buscar('ANYO')?.nombre, 'ANYO');
  });

  test('Ñ también es equivalente', () {
    expect(IndicePersonal.claveEquivalente('AÑO'), 'ANO');
    expect(IndicePersonal.claveEquivalente('ANYO'), 'ANO');
    expect(IndicePersonal([_g('ANYO')]).buscar('AÑO')?.nombre, 'ANYO');
  });

  test('las variantes del token se buscan por su base', () {
    final i = IndicePersonal([_g('BANCO')]);
    expect(i.buscar('BANCO_VAR02')?.nombre, 'BANCO');
    expect(i.buscar('banco')?.nombre, 'BANCO');
  });

  test('solo cuentan las listas', () {
    final i = IndicePersonal([
      _g('HOLA', estado: GlosaUsuario.estadoProcesando),
      _g('CASA', estado: GlosaUsuario.estadoRechazado),
      _g('MESA', estado: GlosaUsuario.estadoError),
    ]);
    expect(i.isEmpty, isTrue);
    expect(i.buscar('HOLA'), isNull);
  });

  test('misma clave: gana la más reciente', () {
    final i = IndicePersonal([
      _g('BANCO', id: 'vieja', dia: 2),
      _g('BANCO_VAR02', id: 'nueva', dia: 9),
    ]);
    expect(i.buscar('BANCO')?.id, 'nueva');
  });

  test('las letras deletreadas nunca son personales', () {
    final i = IndicePersonal([_g('A')]);
    expect(i.buscar('LETRA:A'), isNull);
    expect(i.buscar(' '), isNull);
  });

  test('palabras con NY propia (CONYUGE) siguen encontrándose', () {
    final i = IndicePersonal([_g('CONYUGE')]);
    expect(i.buscar('CONYUGE')?.nombre, 'CONYUGE');
  });

  test('fromJson lee json_sha256', () {
    final g = GlosaUsuario.fromJson({
      'id': 1,
      'usuario_id': 'u1',
      'nombre': 'HOLA',
      'estado': 'listo',
      'json_sha256': 'ab12',
    });
    expect(g.jsonSha256, 'ab12');
    expect(g.copyWith(nombre: 'CHAO').jsonSha256, 'ab12');
  });

  group('PersonalesEnLinea', () {
    late _ServicioFalso servicio;
    late _CacheFalsa cache;
    String? uid;
    var ahora = DateTime.utc(2026, 10, 14, 9);

    PersonalesEnLinea fuente() => PersonalesEnLinea(
          servicio: servicio,
          cache: cache,
          usuario: () => uid,
          reloj: () => ahora,
        );

    setUp(() {
      servicio = _ServicioFalso()..lista = [_g('HOLA')];
      cache = _CacheFalsa();
      uid = 'u1';
    });

    test('sin sesión no hay índice ni consulta', () async {
      uid = null;
      expect(await fuente().indice(), isNull);
      expect(servicio.pedidos, 0);
    });

    test('la lista vive en memoria durante la vigencia y luego se vuelve a pedir', () async {
      final f = fuente();
      expect((await f.indice())!.buscar('HOLA')?.nombre, 'HOLA');
      await f.indice();
      expect(servicio.pedidos, 1);
      expect(cache.limpiezas, [
        ['HOLA'],
      ]);

      ahora = ahora.add(const Duration(minutes: 2));
      servicio.lista = [_g('HOLA'), _g('CASA')];
      expect((await f.indice())!.buscar('CASA')?.nombre, 'CASA');
      expect(servicio.pedidos, 2);
    });

    test('otra cuenta: se descarta la lista anterior', () async {
      final f = fuente();
      await f.indice();
      uid = 'u2';
      servicio.lista = [];
      expect((await f.indice())!.buscar('HOLA'), isNull);
      expect(servicio.pedidos, 2);
    });

    test('sin red: se sigue usando la última lista de la misma cuenta', () async {
      final f = fuente();
      await f.indice();
      ahora = ahora.add(const Duration(minutes: 5));
      servicio.sinRed = true;
      expect((await f.indice())!.buscar('HOLA')?.nombre, 'HOLA');
    });
  });
}
