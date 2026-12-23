# Unity: relación de aspecto de cada video en vez de un valor fijo

**Estado:** plan redactado, **no aplicado**. Toca `Assets/LectorMediaPipe.cs`, archivo crítico: antes de aplicarlo, `git status` limpio, este plan aprobado y un cambio por fase (`AGENTS.md` del repo Unity).
**Base:** repo `vitaanimacion`, commit `c098f6a` (rama `antigravity/diagnostico-v571`).
**Fecha:** 2026-09-30
**Relacionado:** `vita_pipeline/docs/PILOTO_retargeting.md` §4 (orden de validación en el dispositivo).

Este cambio es independiente del protocolo de corpus remoto (`UNITY_diff_protocolo_corpus.md`) y puede aplicarse antes o después.

## El bug

MediaPipe da x e y como fracciones del **ancho** y del **alto** de la imagen: no son la misma unidad. Unity lo corrige multiplicando x (y z, que MediaPipe da en la escala de x) por `escalaAspecto` al leer cada punto (`Raw()`, línea 5364):

```csharp
public float escalaAspecto = 1.77f;          // línea 271, Inspector: 1.77 en SampleScene y TestAvatarFacial
...
float x = p.x * escalaAspecto; ...
float z = p.z * escalaAspecto; ...
```

**1,77 es la relación de un video 16:9, pero el corpus es 4:3:**

| Corpus | Archivos | ~4:3 (1,2–1,45) | 16:9 | Otro |
|---|---:|---:|---:|---:|
| Unity `JSON_VITA` (actual) | 4.997 | 4.891 (98 %) | 105 | 1 (540×360) |
| v5.7.7 | 4.964 | 4.861 | 102 | 1 |

En un video 4:3, la escala horizontal queda un 32 % por encima de la real frente a la vertical (1,77 / 1,34). El retargeting divide por el ancho de hombros, que es horizontal, así que el efecto neto es que **las distancias verticales llegan al avatar un 25 % más cortas** que en el video (subir la mano, llevarla a la cara), y la forma de la mano se deforma igual.

## El cambio

### Fase 1: leer el aspecto de cada JSON

1. **`MetadataLSE`** (línea 82): dos campos nuevos. `JsonUtility` los rellena desde las claves `ancho` y `alto` que el generador ya escribe:
   ```csharp
   public int ancho;
   public int alto;
   ```
2. **Campo de trabajo** junto a `escalaAspecto` (línea 271). `escalaAspecto` queda como valor por defecto para los JSON sin datos:
   ```csharp
   [Tooltip("Solo para JSON sin ancho/alto en la metadata")]
   public float escalaAspecto = 1.77f;
   float escalaAspectoVideo = 1.77f;   // la del video en curso
   ```
3. **`CargarDatosVideo`** (línea 1300), junto a la lectura de `fps`, que ya sigue este patrón:
   ```csharp
   var md = datosVideo != null ? datosVideo.metadata : null;
   escalaAspectoVideo = (md != null && md.ancho > 0 && md.alto > 0) ? (float)md.ancho / md.alto : escalaAspecto;
   if (md == null || md.ancho <= 0 || md.alto <= 0)
       Debug.LogWarning($"[V.I.T.A. ASPECTO] {md?.glosa}: sin ancho/alto, uso {escalaAspecto}");
   ```
4. **`Raw()`** (líneas 5367 y 5369): `escalaAspecto` → `escalaAspectoVideo`.
5. **Telemetría** (línea 2623): la columna `escala_aspecto` pasa a registrar `escalaAspectoVideo`, el valor efectivo. **Sin columnas nuevas**: el CSV mantiene sus 136 columnas.

**Qué hay que revisar:**
- `CapturarSnapshotTransicion` guarda los objetivos del IK (en el espacio del mundo, sin problema) y la última mano filtrada (`observadaFiltradaDer/Izq`). Si esa mano está en el espacio del video, al pasar de un video 16:9 a uno 4:3 la transición mezclaría dos escalas. Hay que verificarlo en la validación con una secuencia que alterne señas de los dos tipos.
- `MEDIA.json` lleva una corrección manual de −90° en Y (vista lateral, `fix_sideview_corrected_v574`). Con el aspecto nuevo, lo que era profundidad pasa a escalarse como x: revisar esa seña aparte.

### Qué JSON no tienen ancho/alto

- **Ninguna glosa:** las 4.997 del corpus de Unity y las 4.964 de v5.7.7 los tienen.
- **Solo los dos stubs del alfabeto,** `JSON_ALFA/A.json` y `JSON_ALFA/M.json`. No tienen frames y Unity los salta (`estado_captura = STUB`), así que nunca pasan por `Raw()`.
- **Las letras nuevas** que genere `feat/videos-locales` llevarán `ancho` y `alto`, como cualquier JSON del generador.
- **Qué hacer si llega uno sin datos:** se usa el valor del Inspector y se avisa en el log (paso 3). No hace falta rellenar nada hoy. Si en el futuro aparece un JSON sin datos, se regenera o se le añade la metadata; no se corrige en Unity.

## Qué efecto se espera

Con el aspecto real, las distancias horizontales no cambian (el ancho de hombros se escala igual) y **las verticales crecen un 33 %** en los videos 4:3. Aproximación sobre 800 videos del corpus: porcentaje de posiciones del brazo más allá del alcance del avatar (brazo / ancho de hombros de Ch33 = 1,2276):

| | Peso de profundidad | k = 1 | k = 0,687 | k = 0,622 |
|---|---:|---:|---:|---:|
| Aspecto fijo 1,77 (hoy) | 0,35 | 20,2 % | 0,2 % | 0,2 % |
| **Aspecto de cada video** | 0,35 | 36,2 % | 0,2 % | 0,2 % |
| Aspecto de cada video | 0,20 | 11,8 % | 0,0 % | 0,0 % |
| Aspecto de cada video | 0 | 10,9 % | 0,0 % | 0,0 % |

Con cualquiera de los dos factores de retargeting, la corrección no saca más manos del alcance. Pero las señas se verán más altas, más cerca de lo que hace el intérprete. Es una aproximación: se mide la distancia al hombro en el espacio de MediaPipe y no se modelan los límites propios de Unity. Se confirma en el dispositivo.

## Cómo validarlo

Primer paso del orden de `PILOTO_retargeting.md` §4:
1. Aplicar la fase 1 con el factor actual (`factorRetargeting = 0,622`, peso de profundidad 0,35).
2. Probar las 6 señas de prueba (HOLA, ARQUITECTO, BANCO, BUENOS_DIAS, CORRER, ESQUINA), más MEDIA y una secuencia que alterne un video 16:9 y uno 4:3.
3. Grabar la pantalla antes y después.
4. Comprobar en el log `[V.I.T.A. ASPECTO]` que ninguna glosa usó el valor por defecto.
5. Commit. Solo entonces se pasa a comparar `k` y el peso de profundidad.
