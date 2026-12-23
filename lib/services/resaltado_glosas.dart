/// Qué posición de la franja de glosas resaltar cuando Unity avisa con
/// `VITA_GLOSA_START:{glosa}`.
///
/// Unity avisa por nombre (su glosa base), no por posición, y en el orden de la
/// secuencia; se salta las glosas que no encuentra y no avisa de las letras.
/// Por eso se busca hacia delante desde la posición siguiente a la última
/// resaltada: con glosas repetidas (TENER … TENER) se resalta la aparición
/// actual y no la primera.
library;

final RegExp _sufijoVariante = RegExp(r'_VAR\d+$');

/// La misma clave que usa Unity (`NormalizarClaveGlosa` + `ObtenerGlosaBase`):
/// mayúsculas, `-` y espacios a `_`, sin `_` repetidos ni en los extremos, y sin
/// el sufijo `_VARnn`.
String claveGlosaUnity(String glosa) {
  var k = glosa.trim().toUpperCase().replaceAll('-', '_').replaceAll(' ', '_');
  while (k.contains('__')) {
    k = k.replaceAll('__', '_');
  }
  if (k.startsWith('_')) k = k.substring(1);
  if (k.endsWith('_')) k = k.substring(0, k.length - 1);
  return k.replaceFirst(_sufijoVariante, '');
}

/// Glosa que la app pone antes de cada palabra deletreada, salvo si abre la
/// frase. Separa las palabras y, como es una glosa, Unity la anuncia con
/// `VITA_GLOSA_START`: ese aviso resalta el chip de la palabra que sigue.
const String glosaPausaDeletreo = 'PAUSA_DELETREO';

/// Posición del próximo deletreo (`[palabra]`) de [franja] a partir de
/// [desde], o -1. Es el chip que se resalta al empezar su pausa.
int posicionDeletreoSiguiente(List<String> franja, int desde) {
  for (var i = desde < 0 ? 0 : desde; i < franja.length; i++) {
    if (franja[i].startsWith('[')) return i;
  }
  return -1;
}

/// Desde dónde buscar el primer aviso de Unity. Si la frase empieza con un
/// deletreo, su chip ya está resaltado y no tiene pausa delante: la primera
/// pausa corresponde al deletreo siguiente.
int inicioBusqueda(List<String> franja) =>
    franja.isNotEmpty && franja.first.startsWith('[') ? 1 : 0;

/// Posición de [glosaUnity] en [franja] a partir de [desde], o -1 si no está.
/// Los deletreos de la franja (`[palabra]`) no se emparejan: Unity no los avisa.
int posicionGlosaIniciada(List<String> franja, String glosaUnity, int desde) {
  final clave = claveGlosaUnity(glosaUnity);
  for (var i = desde < 0 ? 0 : desde; i < franja.length; i++) {
    final g = franja[i];
    if (g.startsWith('[')) continue;
    if (claveGlosaUnity(g) == clave) return i;
  }
  return -1;
}
