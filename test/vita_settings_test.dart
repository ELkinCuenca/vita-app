import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vita_app/vita_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('la velocidad cicla 0.5 → 0.75 → 1 → 1.25 → 0.5 y se guarda', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppSettings();
    await s.init();
    expect(s.velocidad, 1.0);
    expect(await s.ciclarVelocidad(), 1.25);
    expect(await s.ciclarVelocidad(), 0.5);
    expect(await s.ciclarVelocidad(), 0.75);
    expect(await s.ciclarVelocidad(), 1.0);
    await s.ciclarVelocidad();
    final otra = AppSettings();
    await otra.init();
    expect(otra.velocidad, 1.25);
  });

  test('velocidad guardada fuera de la lista: se usa 1', () async {
    SharedPreferences.setMockInitialValues({'velocidad_avatar': 2.0});
    final s = AppSettings();
    await s.init();
    expect(s.velocidad, 1.0);
  });

  test('usar mis señas: activado por defecto y se guarda', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppSettings();
    await s.init();
    expect(s.usarMisSenas, isTrue);
    await s.setUsarMisSenas(false);
    final otra = AppSettings();
    await otra.init();
    expect(otra.usarMisSenas, isFalse);
  });

  test('la esquina del botón se guarda; por defecto arriba a la derecha',
      () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppSettings();
    await s.init();
    expect(s.esquinaVelocidad, EsquinaVelocidad.superiorDerecha);
    await s.setEsquinaVelocidad(EsquinaVelocidad.inferiorIzquierda);
    final otra = AppSettings();
    await otra.init();
    expect(otra.esquinaVelocidad, EsquinaVelocidad.inferiorIzquierda);
    expect(otra.esquinaVelocidad.arriba, isFalse);
    expect(otra.esquinaVelocidad.izquierda, isTrue);
  });
}
