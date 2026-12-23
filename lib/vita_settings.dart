import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class HistorialEntry {
  final String texto;
  final List<String> glosas;
  final DateTime timestamp;

  HistorialEntry({
    required this.texto,
    required this.glosas,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'texto': texto,
        'glosas': glosas,
        'ts': timestamp.millisecondsSinceEpoch,
      };

  factory HistorialEntry.fromJson(Map<String, dynamic> j) => HistorialEntry(
        texto: j['texto'] as String,
        glosas: (j['glosas'] as List).cast<String>(),
        timestamp: DateTime.fromMillisecondsSinceEpoch(j['ts'] as int),
      );
}

/// Esquina fija de la vista del avatar donde va el botón de velocidad.
enum EsquinaVelocidad {
  superiorIzquierda('Arriba a la izquierda'),
  superiorDerecha('Arriba a la derecha'),
  inferiorIzquierda('Abajo a la izquierda'),
  inferiorDerecha('Abajo a la derecha');

  const EsquinaVelocidad(this.etiqueta);
  final String etiqueta;
  bool get arriba =>
      this == superiorIzquierda || this == superiorDerecha;
  bool get izquierda =>
      this == superiorIzquierda || this == inferiorIzquierda;
}

class AppSettings extends ChangeNotifier {
  /// Velocidades del botón, en el orden en que se ciclan. 1 = la validada.
  static const List<double> velocidades = [0.5, 0.75, 1.0, 1.25];

  double velocidad = 1.0;
  EsquinaVelocidad esquinaVelocidad = EsquinaVelocidad.superiorDerecha;
  double textScale = 1.0;
  String localeId = 'es_EC';
  List<String> availableLocales = const ['es_EC'];
  ThemeMode themeMode = ThemeMode.system;
  List<HistorialEntry> historial = [];
  bool onboardingCompleto = false;

  /// Si la cuenta tiene una glosa personal lista, el avatar la usa en lugar
  /// de la oficial.
  bool usarMisSenas = true;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    onboardingCompleto = prefs.getBool('onboarding_completo') ?? false;
    usarMisSenas = prefs.getBool('usar_mis_senas') ?? true;
    final v = prefs.getDouble('velocidad_avatar');
    if (v != null && velocidades.contains(v)) velocidad = v;
    final esquina = prefs.getString('esquina_velocidad');
    esquinaVelocidad = EsquinaVelocidad.values.firstWhere(
        (e) => e.name == esquina,
        orElse: () => EsquinaVelocidad.superiorDerecha);
    final raw = prefs.getStringList('historial') ?? [];
    historial = raw
        .map((s) {
          try {
            return HistorialEntry.fromJson(
                jsonDecode(s) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<HistorialEntry>()
        .toList();
  }

  Future<void> addToHistorial(HistorialEntry entry) async {
    historial.removeWhere((e) => e.texto == entry.texto);
    historial.insert(0, entry);
    if (historial.length > 50) historial.removeLast();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        'historial', historial.map((e) => jsonEncode(e.toJson())).toList());
  }

  Future<void> clearHistorial() async {
    historial = [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('historial');
  }

  Future<void> setOnboardingCompleto() async {
    onboardingCompleto = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_completo', true);
  }

  /// Pasa a la siguiente velocidad (0.5 → 0.75 → 1 → 1.25 → 0.5) y la guarda.
  Future<double> ciclarVelocidad() async {
    final i = velocidades.indexOf(velocidad);
    velocidad = velocidades[(i + 1) % velocidades.length];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('velocidad_avatar', velocidad);
    return velocidad;
  }

  Future<void> setEsquinaVelocidad(EsquinaVelocidad e) async {
    esquinaVelocidad = e;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('esquina_velocidad', e.name);
  }

  Future<void> setUsarMisSenas(bool v) async {
    usarMisSenas = v;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('usar_mis_senas', v);
  }

  void setTextScale(double v) {
    textScale = v;
    notifyListeners();
  }

  void setLocale(String v) {
    localeId = v;
    notifyListeners();
  }

  void setThemeMode(ThemeMode mode) {
    themeMode = mode;
    notifyListeners();
  }

  void initFromStt(List<String> ids, String best) {
    final esLocales = ids.where((id) => id.startsWith('es')).toList();
    availableLocales = esLocales.isNotEmpty ? esLocales : ['es_EC'];
    if (best.isNotEmpty) localeId = best;
    notifyListeners();
  }
}
