# Unity — diff redactado del protocolo de corpus remoto

**Estado:** redactado, **no aplicado**. Esta iteración no toca Unity: no hay hardware para reexportar.
**Base del diff:** repo `vitaanimacion`, commit `c098f6a` (rama `antigravity/diagnostico-v571`). `TraductorAPI.cs` y `LectorMediaPipe.cs` sin cambios locales.
**Fecha:** 2026-09-23 · actualizado 2026-09-24 (decisiones §5, fases §6) y 2026-09-25 (Ñ → ENIE, §3.7)

Contraparte en Flutter, ya commiteada en `vita_app` (rama `feat/corpus-remoto`):

- `lib/services/unity_protocolo.dart`: codifica los mensajes que este diff recibe.
- `lib/services/corpus_service.dart`: descarga y caché del corpus.

---

## 1. Qué cambia

| # | Archivo | Cambio |
|---:|---|---|
| 1 | `TraductorAPI.cs` | Nuevo `RecibirMensaje(string)`: despacha `VITA_GLOSA_JSON` y `VITA_PLAY`, y emite `VITA_READY` |
| 2 | `LectorMediaPipe.cs` | Variantes **indexadas por nombre de archivo**: registrar dos veces el mismo archivo lo reemplaza |
| 3 | `LectorMediaPipe.cs` | Un único punto de registro, `RegistrarVariante`, para Resources síncrono, Resources asíncrono y Flutter |
| 4 | `LectorMediaPipe.cs` | Nuevo `RegistrarGlosaDesdeJson(nombre, json)` público |
| 5 | `LectorMediaPipe.cs` | El desalojo del LRU y el `Clear` también limpian el índice por archivo |
| 6 | `LectorMediaPipe.cs` | El desalojo del LRU salta las bases de la cola activa y del lote entrante (§3.5) |
| 7 | `TraductorAPI.cs` + getter en `LectorMediaPipe.cs` | `VITA_PLAY` durante una animación = cancelación implícita con fade a neutral, y después el lote nuevo (§2) |
| 8 | `LectorMediaPipe.cs` | La letra `Ñ` se carga desde `JSON_ALFA/ENIE.json` (§3.7) |

**Lo que no cambia:** `RecibirGlosasDesdeFlutter`, `CancelarSecuencia`, `SetBackgroundColor`, `LRU_MAX = 50`, `SeleccionarMejorVariante`, la reproducción y el respaldo a `Resources`. El APK sigue funcionando con el camino viejo hasta que Flutter active el nuevo. Excepción deliberada: el cambio 6 también protege la cola del camino viejo (ver §3.5).

### Por qué indexar por archivo

Hoy los dos registradores hacen `glosarioPorGlosaBase[bg].Add(vd)` sin comprobar nada. Si `BANCO` ya estaba en caché, cargada desde `Resources`, y Flutter vuelve a enviarla, la lista acabaría con las variantes duplicadas. Indexar por nombre de archivo (`BANCO`, `BANCO_VAR02`…) hace que el registro sea idempotente sea cual sea el origen. No hace falta ninguna noción de "lote".

---

## 2. `Assets/TraductorAPI.cs`

Añadir después de `RecibirGlosasDesdeFlutter` (línea 67):

```diff
+    private const string PREFIJO_GLOSA_JSON = "VITA_GLOSA_JSON:";
+    private const string PREFIJO_PLAY       = "VITA_PLAY:";
+
+    // Llamado por Flutter via UnitySendMessage("TraductorAPI", "RecibirMensaje", msg).
+    // Protocolo: vita_app/lib/services/unity_protocolo.dart
+    //   VITA_GLOSA_JSON:{nombre}:{json}  registra una variante (nombre = archivo sin .json.gz)
+    //   VITA_PLAY:{csv}                  responde VITA_READY y reproduce
+    // UnitySendMessage entrega en orden: al llegar VITA_PLAY, todos los
+    // VITA_GLOSA_JSON anteriores ya están registrados.
+    public void RecibirMensaje(string mensaje)
+    {
+        if (string.IsNullOrEmpty(mensaje)) return;
+
+        if (mensaje.StartsWith(PREFIJO_GLOSA_JSON, System.StringComparison.Ordinal))
+        {
+            // Separar por los DOS PRIMEROS ':' — el JSON contiene ':' siempre.
+            int inicio = PREFIJO_GLOSA_JSON.Length;
+            int sep = mensaje.IndexOf(':', inicio);
+            if (sep <= inicio)
+            {
+                Debug.LogWarning("[VITA-PROTOCOLO] VITA_GLOSA_JSON sin nombre");
+                return;
+            }
+            string nombre = mensaje.Substring(inicio, sep - inicio);
+            string json   = mensaje.Substring(sep + 1);
+            lectorMediaPipe?.RegistrarGlosaDesdeJson(nombre, json);
+            return;
+        }
+
+        if (mensaje.StartsWith(PREFIJO_PLAY, System.StringComparison.Ordinal))
+        {
+            string csv = mensaje.Substring(PREFIJO_PLAY.Length);
+            if (_coroutinePlay != null) StopCoroutine(_coroutinePlay);
+            _coroutinePlay = StartCoroutine(ReproducirTrasCancelar(csv));
+            return;
+        }
+
+        Debug.LogWarning($"[VITA-PROTOCOLO] Mensaje desconocido: {mensaje.Substring(0, System.Math.Min(40, mensaje.Length))}");
+    }
+
+    private Coroutine _coroutinePlay = null;
+    private const float MAX_ESPERA_FADE = 1f;   // el fade dura 0,3 s; margen por si se queda colgado
+
+    // VITA_PLAY durante una animación = cancelación implícita (decisión §5.1):
+    // la misma lógica que CancelarSecuencia, incluido el fade a pose neutral,
+    // y después el lote nuevo.
+    //
+    // Hay que ESPERAR a que termine el fade: ReproducirSecuenciaGlosas pone
+    // _fadeToNeutralActivo = false en su primera línea (LectorMediaPipe.cs:1171),
+    // así que reproducir en el mismo frame cortaría el fade en el frame 0 y el
+    // avatar saltaría de la pose interrumpida a la primera glosa nueva.
+    private IEnumerator ReproducirTrasCancelar(string csv)
+    {
+        if (estaReproduciendo)
+        {
+            SendToFlutter.Send("[VITA-TIMING] PLAY cancela la animación en curso");
+            CancelarSecuencia("");
+        }
+
+        float limite = Time.realtimeSinceStartup + MAX_ESPERA_FADE;
+        while (lectorMediaPipe != null && lectorMediaPipe.FadeANeutralActivo
+               && Time.realtimeSinceStartup < limite)
+            yield return null;
+
+        _coroutinePlay = null;
+        SendToFlutter.Send("VITA_READY");
+        RecibirGlosasDesdeFlutter(csv);
+    }
```

`VITA_PLAY` reutiliza `RecibirGlosasDesdeFlutter` para no duplicar el arranque de la corrutina ni las trazas `T_A`…`T_D`. Las glosas ya registradas pasan por `Vita_IniciarCargaAsync`, que las encuentra en `glosarioPorGlosaBase` y solo les hace `LruTocar`.

Notas sobre la cancelación implícita:

- **También espera un fade ya en curso.** Si el usuario pulsó *parar* y enseguida llega un `VITA_PLAY`, `estaReproduciendo` ya es `false` pero el fade sigue activo. El mismo bucle lo espera, así el camino nuevo nunca corta el fade. El camino viejo (`RecibirGlosasDesdeFlutter` directo) sigue sin esperar, como hoy.
- **`VITA_READY` sale después del fade**, justo antes de reproducir. El retraso en Flutter es de 0,3 s como máximo.
- **La animación cancelada no emite `VITA_ANIMATION_DONE`.** Es el comportamiento actual de `CancelarSecuencia` y Flutter no lo necesita: el nuevo `VITA_READY` ya indica que empieza otro lote.
- **Un segundo `VITA_PLAY` durante la espera** detiene la corrutina anterior (`_coroutinePlay`) y gana el último. Así se evitan dos reproducciones encadenadas.
- `StopCoroutine(_coroutinePlay)` solo afecta a corrutinas de `TraductorAPI`. `Vita_CancelarSecuencia` hace `StopAllCoroutines()` sobre `LectorMediaPipe`, que es otro `MonoBehaviour`, así que no la toca.
- Requiere `using System.Collections;`, que ya está en el archivo (línea 1).

---

## 3. `Assets/LectorMediaPipe.cs`

### 3.1 Campo nuevo (junto a la línea 204)

```diff
     private System.Collections.Generic.Dictionary<string, System.Collections.Generic.List<VideoData>> glosarioPorGlosaBase = new System.Collections.Generic.Dictionary<string, System.Collections.Generic.List<VideoData>>();
+    // Variantes de cada glosa base indexadas por nombre de archivo normalizado
+    // (BANCO, BANCO_VAR02…). glosarioPorGlosaBase[bg] se reconstruye desde aquí,
+    // así que registrar dos veces el mismo archivo lo reemplaza.
+    private readonly System.Collections.Generic.Dictionary<string, System.Collections.Generic.Dictionary<string, VideoData>> _variantesPorArchivo = new System.Collections.Generic.Dictionary<string, System.Collections.Generic.Dictionary<string, VideoData>>();
+    // Bases recibidas por VITA_GLOSA_JSON desde el último ReproducirSecuenciaGlosas:
+    // el lote que Flutter está armando. El LRU no puede desalojarlas (§3.5).
+    private readonly System.Collections.Generic.HashSet<string> _basesLoteEntrante = new System.Collections.Generic.HashSet<string>();
     private const int LRU_MAX = 50;
```

Junto a `_fadeToNeutralActivo` (línea 210), un getter de solo lectura para que `TraductorAPI` espere al fade:

```diff
     private bool _fadeToNeutralActivo = false;
+    public bool FadeANeutralActivo => _fadeToNeutralActivo;
```

### 3.2 Punto único de registro (nuevo, antes de `CargarGlosaLazy`, línea 935)

Reúne la lógica que hoy está duplicada en `TryLoad` (líneas 950-968) y en `Registrar` (líneas 1025-1042), incluida la intercepción de STUB.

```diff
+    // Registra una variante. Devuelve la glosa base, o null si era un STUB
+    // (va a stubsAlfabeto) o no tenía clave. Idempotente por nombre de archivo.
+    private string RegistrarVariante(string archivo, VideoData vd)
+    {
+        if (string.IsNullOrEmpty(vd.metadata.glosa))
+            vd.metadata.glosa = NormalizarClaveGlosa(archivo);
+
+        if ((vd.metadata.estado_captura ?? "").Trim().ToUpperInvariant() == "STUB")
+        {
+            string clave = NormalizarClaveGlosa(vd.metadata.glosa);
+            if (!string.IsNullOrEmpty(clave) && !stubsAlfabeto.ContainsKey(clave))
+                stubsAlfabeto[clave] = vd;
+            return null;
+        }
+
+        string norm = NormalizarClaveGlosa(vd.metadata.glosa);
+        if (string.IsNullOrEmpty(norm)) return null;
+        string bg = ObtenerGlosaBase(norm);
+
+        if (!_variantesPorArchivo.TryGetValue(bg, out var porArchivo))
+        {
+            porArchivo = new System.Collections.Generic.Dictionary<string, VideoData>();
+            _variantesPorArchivo[bg] = porArchivo;
+        }
+        porArchivo[NormalizarClaveGlosa(archivo)] = vd;
+        glosarioPorGlosaBase[bg] = new System.Collections.Generic.List<VideoData>(porArchivo.Values);
+        return bg;
+    }
+
+    // Llamado por TraductorAPI.RecibirMensaje con un VITA_GLOSA_JSON.
+    // nombre = archivo sin .json.gz (MAS_VAR02).
+    public bool RegistrarGlosaDesdeJson(string nombre, string json)
+    {
+        float t0 = Time.realtimeSinceStartup;
+        try
+        {
+            VideoData vd = JsonUtility.FromJson<VideoData>(json);
+            if (vd == null || vd.metadata == null)
+            {
+                Debug.LogWarning($"[V.I.T.A. REMOTO] {nombre}: JSON sin metadata");
+                return false;
+            }
+            string bg = RegistrarVariante(nombre, vd);
+            if (bg != null)
+            {
+                _basesLoteEntrante.Add(bg);   // protegida hasta que empiece su secuencia
+                LruTocar(bg);
+            }
+            SendToFlutter.Send($"[VITA-TIMING] REMOTO {nombre} parse={(Time.realtimeSinceStartup - t0) * 1000:F0}ms chars={json.Length}");
+            return true;
+        }
+        catch (System.Exception ex)
+        {
+            Debug.LogWarning($"[V.I.T.A. REMOTO] Error registrando {nombre}: {ex.Message}");
+            return false;
+        }
+    }
```

### 3.3 `CargarGlosarioDesdeCarpeta` (línea 931)

```diff
         glosarioPorGlosaBase.Clear();
+        _variantesPorArchivo.Clear();
```

### 3.4 `CargarGlosaLazy` → `TryLoad` (líneas 950-968)

```diff
                 SendToFlutter.Send($"[VITA-TIMING] LOAD {nombre} resLoad=…");
                 if (vd == null || vd.metadata == null) return;
-                if (string.IsNullOrEmpty(vd.metadata.glosa))
-                    vd.metadata.glosa = NormalizarClaveGlosa(nombre);
-
-                // Intercept: stub → stubsAlfabeto, nunca a glosarioPorGlosaBase
-                if ((vd.metadata.estado_captura ?? "").Trim().ToUpperInvariant() == "STUB")
-                {
-                    string clave = NormalizarClaveGlosa(vd.metadata.glosa);
-                    if (!string.IsNullOrEmpty(clave) && !stubsAlfabeto.ContainsKey(clave))
-                        stubsAlfabeto[clave] = vd;
-                    return;
-                }
-
-                string norm = NormalizarClaveGlosa(vd.metadata.glosa);
-                if (string.IsNullOrEmpty(norm)) return;
-                string bg = ObtenerGlosaBase(norm);
-                if (!glosarioPorGlosaBase.ContainsKey(bg))
-                    glosarioPorGlosaBase[bg] = new System.Collections.Generic.List<VideoData>();
-                glosarioPorGlosaBase[bg].Add(vd);
+                RegistrarVariante(nombre, vd);
```

### 3.5 `LruTocar`: desalojo protegido (líneas 994-1000)

Decisión §5.2: **el desalojo no puede sacar bases de la cola activa.** Es la misma regla que aplica la caché en disco de Flutter con su lote en curso.

Con el protocolo nuevo hay un matiz. Los `VITA_GLOSA_JSON` llegan **antes** que `VITA_PLAY`, así que mientras se registra el lote la cola (`secuenciaGlosasPendientes`) todavía no lo contiene. Proteger solo la cola dejaría sin resolver justo el caso que motivó la decisión: un lote de más de 50 bases desalojaría sus propias primeras glosas al registrarse. Por eso se protege la cola activa **y** el lote entrante (`_basesLoteEntrante`). Juntos equivalen a "el lote en curso" de Flutter.

```diff
-            while (_lruOrden.Count > LRU_MAX)
-            {
-                string evictar = _lruOrden.Last.Value;
-                _lruOrden.RemoveLast();
-                _lruNodos.Remove(evictar);
-                glosarioPorGlosaBase.Remove(evictar);
-            }
+            // Del menos reciente al más reciente, saltando las protegidas. Si
+            // todas lo están, el LRU supera LRU_MAX temporalmente (igual que la
+            // caché de Flutter) en lugar de romper la secuencia.
+            var nodo = _lruOrden.Last;
+            while (_lruOrden.Count > LRU_MAX && nodo != null)
+            {
+                var anterior = nodo.Previous;
+                string evictar = nodo.Value;
+                if (!EsBaseProtegida(evictar))
+                {
+                    _lruOrden.Remove(nodo);
+                    _lruNodos.Remove(evictar);
+                    glosarioPorGlosaBase.Remove(evictar);
+                    _variantesPorArchivo.Remove(evictar);
+                }
+                nodo = anterior;
+            }
```

Método nuevo, junto a `LruTocar`:

```diff
+    // Una base no se desaloja si está en el lote entrante o en la cola activa.
+    // La cola guarda tokens crudos ("banco", "LETRA:A"), así que se normalizan
+    // como en IntentarCargarGlosa. Solo se evalúa al desalojar, que es raro,
+    // y la cola tiene decenas de elementos como mucho.
+    private bool EsBaseProtegida(string baseG)
+    {
+        if (_basesLoteEntrante.Contains(baseG)) return true;
+        foreach (var g in secuenciaGlosasPendientes)
+        {
+            if (g.StartsWith("LETRA:", System.StringComparison.OrdinalIgnoreCase)) continue;
+            if (ObtenerGlosaBase(NormalizarClaveGlosa(g)) == baseG) return true;
+        }
+        return false;
+    }
```

El lote entrante pasa a ser cola en `ReproducirSecuenciaGlosas` (línea 1178). A partir de ahí lo protege la cola, así que el conjunto se vacía:

```diff
         secuenciaGlosasPendientes = new System.Collections.Generic.List<string>(glosas);
+        _basesLoteEntrante.Clear();
```

Y en `CargarGlosarioDesdeCarpeta` (§3.3), junto a los otros `Clear()`:

```diff
+        _basesLoteEntrante.Clear();
```

Alcance y límites:

- **La glosa que se está animando no está en la cola**: `AvanzarSiguienteGlosa` la saca antes de cargarla. Desalojar su base no la interrumpe, porque `CargarDatosVideo` ya tiene su `VideoData` en `datosVideo`.
- **El camino viejo también se beneficia.** La precarga de `Vita_IniciarCargaAsync` desde `Resources` pasa por el mismo `LruTocar` y la cola ya está fijada, así que una frase larga tampoco desaloja sus propias glosas.
- **Si Flutter envía JSON y nunca manda `VITA_PLAY`** (el usuario abandonó), esas bases siguen protegidas hasta la siguiente secuencia. El coste está acotado al tamaño de un lote.
- Añadir `_basesLoteEntrante.Clear()` también en `Vita_CancelarSecuencia` **no** es correcto: con la cancelación implícita (§2), el lote nuevo ya registrado tiene que seguir protegido durante el fade.

### 3.6 Carga asíncrona: el callback recibe el nombre de archivo (líneas 1004-1046)

`Registrar` no conocía el archivo y usaba `baseG` como nombre de respaldo. Ahora recibe el nombre real para indexar por él. Si falta `metadata.glosa`, la base resultante es la misma que antes: `X_VAR02` y `X` normalizan a la base `X`.

```diff
-    private IEnumerator Vita_TryLoadAsync(string carpeta, string nombre, System.Action<VideoData> onLoaded)
+    private IEnumerator Vita_TryLoadAsync(string carpeta, string nombre, System.Action<string, VideoData> onLoaded)
     {
 …
-            if (vd != null && vd.metadata != null) onLoaded?.Invoke(vd);
+            if (vd != null && vd.metadata != null) onLoaded?.Invoke(nombre, vd);
 …
     private IEnumerator Vita_CargarGlosaCoroutine(string baseG)
     {
-        void Registrar(VideoData vd)
-        {
-            if (string.IsNullOrEmpty(vd.metadata.glosa))
-                vd.metadata.glosa = NormalizarClaveGlosa(baseG);
-            if ((vd.metadata.estado_captura ?? "").Trim().ToUpperInvariant() == "STUB")
-            {
-                string clave = NormalizarClaveGlosa(vd.metadata.glosa);
-                if (!string.IsNullOrEmpty(clave) && !stubsAlfabeto.ContainsKey(clave))
-                    stubsAlfabeto[clave] = vd;
-                return;
-            }
-            string norm = NormalizarClaveGlosa(vd.metadata.glosa);
-            if (string.IsNullOrEmpty(norm)) return;
-            string bg = ObtenerGlosaBase(norm);
-            if (!glosarioPorGlosaBase.ContainsKey(bg))
-                glosarioPorGlosaBase[bg] = new System.Collections.Generic.List<VideoData>();
-            glosarioPorGlosaBase[bg].Add(vd);
-        }
+        void Registrar(string archivo, VideoData vd) => RegistrarVariante(archivo, vd);
         yield return StartCoroutine(Vita_TryLoadAsync(rutaCarpetaGlosario, baseG, Registrar));
```

### 3.7 Alfabeto: la Ñ se carga desde `ENIE.json` (`CargarLetraLazy`, línea 1243)

Desde `fix/deletreo-lemas` (vita-pln-api), el PLN deletrea conservando la Ñ y agrupando CH, LL y RR. Flutter envía `LETRA:Ñ`, `LETRA:CH`, `LETRA:LL` y `LETRA:RR`.

**El token viaja sin problemas.** Ñ es U+00D1: pasa por el JSON, el MethodChannel y `UnitySendMessage` sin cambios, e `IntentarCargarGlosa` la conserva (`Substring(6).Trim().ToUpperInvariant()`, línea 1129).

**El archivo no debe llamarse `Ñ.json`.** Si pasa por macOS, git u OneDrive puede quedar guardado en forma descompuesta (NFD: N + tilde combinante). `Resources.Load("JSON_ALFA/Ñ")` busca la forma compuesta (NFC), no lo encuentra y la letra queda como "NO ENCONTRADA" sin ningún error visible. Por eso el archivo se llama **`ENIE.json`** y Unity traduce solo al cargar. CH, LL y RR ya son ASCII (`CH.json`, `LL.json`, `RR.json`) y no necesitan traducción.

```diff
+    // Nombre del archivo de cada letra en JSON_ALFA/. La Ñ no va como "Ñ.json":
+    // un nombre no ASCII puede quedar en NFD al pasar por macOS/git/OneDrive y
+    // Resources.Load no lo encontraría. La clave en stubsAlfabeto sigue siendo "Ñ".
+    static string ArchivoLetra(string letra) => letra == "Ñ" ? "ENIE" : letra;
+
     void CargarLetraLazy(string letra)
     {
         if (stubsAlfabeto.ContainsKey(letra)) return;
-        TextAsset ta = Resources.Load<TextAsset>($"{CARPETA_ALFA}/{letra}");
+        TextAsset ta = Resources.Load<TextAsset>($"{CARPETA_ALFA}/{ArchivoLetra(letra)}");
```

El mensaje de error del mismo método (línea 1256), que imprime `{CARPETA_ALFA}/{letra}`, puede cambiarse igual para mostrar la ruta real. Es opcional.

Al capturar el alfabeto, el pipeline debe escribir `ENIE.json` para la Ñ y **no** `Ñ.json`.

---

## 4. Verificación al aplicarlo

En el Editor, sin dispositivo:

1. **Idempotencia.** Llamar dos veces a `RegistrarGlosaDesdeJson("BANCO", json)` → `glosarioPorGlosaBase["BANCO"].Count == 1`.
2. **Reemplazo.** Registrar `BANCO` desde `Resources` y después el mismo archivo desde Flutter con otro contenido → una sola entrada, la nueva.
3. **Variantes.** Registrar `MAS`, `MAS_VAR02`, `MAS_VAR03` y `MAS_VAR04` → 4 entradas; `SeleccionarMejorVariante` elige igual que cargando desde `Resources`.
4. **Solo variante.** `ABOGADO_VAR02` sin `ABOGADO` → queda bajo la base `ABOGADO`.
5. **Separador.** Un `VITA_GLOSA_JSON` cuyo JSON contiene `"hora":"12:30:45"` se registra intacto.
6. **Desalojo.** Tras más de 50 bases, la desalojada ya no está en ninguno de los dos diccionarios.
7. **Orden.** `VITA_GLOSA_JSON` ×n → `VITA_PLAY` → llega `VITA_READY` antes que el primer `VITA_GLOSA_START`.
8. **Camino viejo.** `RecibirGlosasDesdeFlutter("BANCO,IR")` sigue funcionando igual.
9. **Lote entrante protegido.** Registrar 60 bases por `VITA_GLOSA_JSON` sin `VITA_PLAY` → las 60 siguen en `glosarioPorGlosaBase` (el LRU supera 50 temporalmente).
10. **Cola protegida.** Con una secuencia de 60 bases en curso, una carga que llame a `LruTocar` no desaloja ninguna base pendiente; sí puede desalojar las ya reproducidas.
11. **Vaciado al reproducir.** Tras `ReproducirSecuenciaGlosas`, `_basesLoteEntrante` queda vacío.
12. **Cancelación implícita.** `VITA_PLAY:A` → a mitad de animación, `VITA_PLAY:B` → la animación A se detiene, el avatar hace el fade de 0,3 s a neutral **completo**, llega `VITA_READY` y empieza B. Sin `VITA_ANIMATION_DONE` para A.
13. **Fade ya en curso.** Pulsar *parar* y enviar `VITA_PLAY` antes de 0,3 s → el fade no se corta.
14. **Dos `VITA_PLAY` seguidos** durante el fade → solo se reproduce el último y solo sale un `VITA_READY`.
15. **Fade colgado.** Si `FadeANeutralActivo` no se apaga, la espera termina en `MAX_ESPERA_FADE` (1 s) y reproduce igual.
16. **Ñ.** Con un stub `JSON_ALFA/ENIE.json`, `RecibirGlosasDesdeFlutter("LETRA:Ñ")` registra la letra como `PENDIENTE_CAPTURA` y no como `NO ENCONTRADA`. `LETRA:ñ` en minúscula da lo mismo. `LETRA:CH` busca `CH.json`.

---

## 5. Decisiones (resueltas el 2026-09-24)

1. **`VITA_PLAY` durante una animación → cancelación implícita.** Aplica la misma lógica que `CancelarSecuencia`, con el fade a pose neutral, y después reproduce el lote nuevo. Implementado en §2 (`ReproducirTrasCancelar`). El diff espera a que el fade termine porque `ReproducirSecuenciaGlosas` lo apaga en su primera línea; sin esa espera, el fade se cortaría en el frame 0.
2. **`LRU_MAX = 50`: el desalojo no puede sacar bases de la cola activa.** Es la misma regla que la caché en disco de Flutter. Implementado en §3.5. Además de la cola se protege el lote entrante, porque los `VITA_GLOSA_JSON` llegan antes que `VITA_PLAY`; sin eso, la regla no cubriría el caso de un lote de más de 50 bases.

---

## 6. Cómo aplicarlo (según `AGENTS.md` del repo Unity)

`LectorMediaPipe.cs` es un archivo crítico. `AGENTS.md` exige un solo objetivo funcional por cambio, `git status` limpio antes de empezar, aprobación explícita, `git diff` tras cada edición, compilación y revisión de consola, y un commit por fase. Tampoco permite reemplazos globales ni scripts que reescriban el archivo: **cada bloque de este documento se aplica a mano, como edición localizada.**

Orden propuesto, una fase por commit:

| Fase | Objetivo único | Secciones | Cambia comportamiento |
|---:|---|---|---|
| 1 | Registro unificado e idempotente por nombre de archivo | §3.1 (`_variantesPorArchivo`), §3.2 (`RegistrarVariante`), §3.3, §3.4, §3.6, §3.5 (solo la línea `_variantesPorArchivo.Remove`) | Solo evita duplicados |
| 2 | Protección del LRU | §3.1 (`_basesLoteEntrante`), §3.5 (bucle + `EsBaseProtegida` + los `Clear`) | Sí: el LRU puede superar 50 temporalmente |
| 3 | Recepción de `VITA_GLOSA_JSON` | §3.2 (`RegistrarGlosaDesdeJson`), §2 (`RecibirMensaje`, rama `VITA_GLOSA_JSON`) | No: nada lo envía todavía |
| 4 | `VITA_PLAY`, `VITA_READY` y cancelación implícita | §3.1 (getter `FadeANeutralActivo`), §2 (rama `VITA_PLAY` + `ReproducirTrasCancelar`) | No: nada lo envía todavía |
| 5 | Mapeo `Ñ` → `ENIE.json` | §3.7 | No: no existe ningún archivo de la Ñ todavía |

Las verificaciones de §4 se reparten así: 1-4 y 6 en la fase 1; 9-11 en la 2; 5 en la 3; 7 y 12-15 en la 4; 16 en la 5; la 8 en todas. **Ninguna fase requiere Play Mode para compilar.** Las verificaciones que sí lo requieren necesitan autorización explícita antes de entrar, según `AGENTS.md`.

---

## Anexo — Paso 0: las tres opciones de transporte

Para la prueba con el ThinkPad. `CorpusService` en Flutter expone la ruta del `.json.gz` en caché (`ArchivoLocal.ruta`) y descomprime por separado (`CorpusService.descomprimir`), así que sirve para las tres sin cambios.

| Opción | Flutter envía | Unity hace |
|---|---|---|
| A | `VITA_GLOSA_JSON:{nombre}:{json}` | `RegistrarGlosaDesdeJson` (§3.2) |
| B | ruta al JSON descomprimido | `File.ReadAllText` y después A |
| C | ruta al `.json.gz` de la caché | `GZipStream` y después A |

Para B y C haría falta un prefijo nuevo en el protocolo, por ejemplo `VITA_GLOSA_FILE:{nombre}:{ruta}` y `VITA_GLOSA_GZ:{nombre}:{ruta}`. **No se añade** a `unity_protocolo.dart` hasta que el paso 0 decida.

Receptor de C como referencia:

```csharp
// Requiere: using System.IO; using System.IO.Compression;
private string LeerGzip(string ruta)
{
    using (var archivo = File.OpenRead(ruta))
    using (var gz = new GZipStream(archivo, CompressionMode.Decompress))
    using (var lector = new StreamReader(gz, System.Text.Encoding.UTF8))
        return lector.ReadToEnd();
}
```

**Qué verificar en C bajo IL2CPP Android:**

- **Que `GZipStream` funcione en el build IL2CPP del dispositivo**, no solo en el Editor, que usa Mono. Es justo lo que pediste comprobar.
- **Que el *managed stripping* no elimine `System.IO.Compression`.** Si falla solo en release, probar con un `link.xml` que lo preserve.
- **Permisos de la ruta.** Flutter guarda en `getApplicationSupportDirectory()/corpus/glosas/`, dentro del sandbox de la app. Unity corre en el mismo proceso, así que debería poder leerla. Hay que confirmar la ruta absoluta que recibe.
- **Coste en el hilo principal.** `ReadToEnd` + `JsonUtility.FromJson` sobre 4,4 MB (`DISPOSICIONES012`) se ejecuta en el hilo principal, igual que hoy con `Resources`. Hay que medirlo con la traza `REMOTO … parse=`.

Para comparar A, B y C, medir con el mismo lote en las tres: tiempo en el bridge (Flutter `sendToUnity` → Unity `RecibirMensaje`), lectura/descompresión, `parse` y memoria máxima.
