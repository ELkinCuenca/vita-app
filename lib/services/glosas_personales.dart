import '../config/prototipo_config.dart';
import '../models/glosa_usuario.dart';
import 'auth_service.dart';
import 'cache_personales.dart';
import 'corpus_service.dart';
import 'glosas_service.dart';

/// Glosas personales listas de la cuenta, buscadas por el token del PLN.
///
/// El PLN v2.12 pliega la Ñ en N ("año" → `ANO`) y el corpus nuevo la escribe
/// NY (`ANYO`). Una glosa personal llamada `ANYO` o `ANO` tiene que aparecer
/// con cualquiera de los dos tokens: primero se busca la clave exacta y, si no
/// hay, la clave equivalente (NY y Ñ → N), aplicada igual a los dos lados.
///
/// Solo cuentan las glosas en estado `listo`. Las variantes (`_VAR02`…) se
/// buscan por su glosa base, como en Unity. Si dos glosas comparten clave,
/// gana la procesada o modificada más recientemente.
class IndicePersonal {
  IndicePersonal(Iterable<GlosaUsuario> glosas) {
    for (final g in glosas) {
      if (g.estado != GlosaUsuario.estadoListo) continue;
      final exacta = IndiceCorpus.claveBase(g.nombre);
      if (exacta.isEmpty) continue;
      _quedarseConLaReciente(_exactas, exacta, g);
      _quedarseConLaReciente(_equivalentes, claveEquivalente(g.nombre), g);
    }
  }

  final Map<String, GlosaUsuario> _exactas = {};
  final Map<String, GlosaUsuario> _equivalentes = {};

  bool get isEmpty => _exactas.isEmpty;

  /// Clave base con NY y Ñ plegadas en N: `ANYO`, `AÑO` y `ANO` dan `ANO`.
  static String claveEquivalente(String glosa) =>
      IndiceCorpus.claveBase(glosa.replaceAll('Ñ', 'N').replaceAll('ñ', 'n'))
          .replaceAll('NY', 'N');

  /// La glosa personal para [token], o null. Las letras deletreadas
  /// (`LETRA:A`) nunca son personales.
  GlosaUsuario? buscar(String token) {
    if (token.trim().isEmpty || token.toUpperCase().startsWith('LETRA:')) return null;
    return _exactas[IndiceCorpus.claveBase(token)] ?? _equivalentes[claveEquivalente(token)];
  }

  static void _quedarseConLaReciente(
      Map<String, GlosaUsuario> mapa, String clave, GlosaUsuario g) {
    final actual = mapa[clave];
    if (actual == null || _fecha(g).isAfter(_fecha(actual))) mapa[clave] = g;
  }

  static DateTime _fecha(GlosaUsuario g) =>
      g.procesadoEn ?? g.actualizadoEn ?? g.creadoEn ?? DateTime.utc(0);
}

/// De dónde saca el resolvedor las glosas personales.
abstract class FuentePersonales {
  /// Índice de las glosas listas de la cuenta, o null si no hay sesión o no
  /// se pudo leer.
  Future<IndicePersonal?> indice();

  /// Deja la glosa en disco, lista para `VITA_GLOSA_GZ`.
  Future<PersonalLocal> obtener(GlosaUsuario glosa);
}

/// Glosas personales de Supabase con la lista en memoria (no en disco).
///
/// La lista se vuelve a pedir pasada [vigencia] o si cambia la cuenta. Sin red
/// se sigue usando la última de la misma cuenta. Cada lista nueva limpia de la
/// caché las glosas que ya no están.
class PersonalesEnLinea implements FuentePersonales {
  PersonalesEnLinea({
    GlosasService? servicio,
    CachePersonales? cache,
    String? Function()? usuario,
    DateTime Function()? reloj,
    this.vigencia = const Duration(minutes: 1),
  })  : _servicio = servicio ?? GlosasService(),
        _cache = cache ?? CachePersonales(),
        _usuario = usuario ?? _usuarioActual,
        _reloj = reloj ?? DateTime.now;

  final GlosasService _servicio;
  final CachePersonales _cache;
  final String? Function() _usuario;
  final DateTime Function() _reloj;
  final Duration vigencia;

  String? _uid;
  IndicePersonal? _indice;
  DateTime? _leida;

  static String? _usuarioActual() {
    if (PrototipoConfig.sinLogin) return null;
    try {
      return AuthService().currentUser?.id;
    } catch (_) {
      return null; // Supabase sin inicializar
    }
  }

  @override
  Future<IndicePersonal?> indice() async {
    final uid = _usuario();
    if (uid != _uid) {
      _uid = uid;
      _indice = null;
      _leida = null;
    }
    if (uid == null) return null;
    final leida = _leida;
    if (_indice != null && leida != null && _reloj().difference(leida) < vigencia) {
      return _indice;
    }
    try {
      final lista = await _servicio.listarListas();
      if (_usuario() != uid) return null; // cambió la cuenta mientras tanto
      _indice = IndicePersonal(lista);
      _leida = _reloj();
      try {
        await _cache.limpiar(lista);
      } catch (_) {}
    } catch (_) {
      // Sin red: la última lista de esta cuenta, si la hay.
    }
    return _indice;
  }

  @override
  Future<PersonalLocal> obtener(GlosaUsuario glosa) => _cache.obtener(glosa);
}
