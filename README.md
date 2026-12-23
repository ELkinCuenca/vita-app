# V.I.T.A. — mobile app (Flutter, Android)

Android app of **V.I.T.A.**, a prototype that turns Spanish text or speech into
Ecuadorian Sign Language (LSEC) glosses and plays them on a 3D avatar. The app:

1. takes text, or speech transcribed on the device (`speech_to_text`);
2. sends it to the PLN API ([vita-pln-api](https://github.com/ELkinCuenca/vita-pln-api)), which returns the glosses;
3. plays the glosses on an embedded Unity avatar (`flutter_embed_unity`), fingerspelling the words that have no sign.

Related repositories: [vita-pln-api](https://github.com/ELkinCuenca/vita-pln-api) (glosses and BLEU
evaluation) and [vita-pipeline](https://github.com/ELkinCuenca/vita-pipeline) (corpus processing).

This repository is a clean snapshot of the app at version 1.0.1, the version described in
the article. It has a single commit and no development history.

## Requirements

- Flutter 3.41.7 (Dart ^3.11.5) and JDK 17 (`flutter config --jdk-dir <JDK 17>`).
- Android device or emulator (minimum SDK 21).
- A Supabase project (authentication, and a public Storage bucket for the motion corpus).
- The Unity export of the avatar in `android/unityLibrary/` (see below).

## Configuration

Copy the template and fill in your own Supabase project:

```bash
cp env.example.json env.json
```

`env.example.json` defines:

| Key | What it is |
|---|---|
| `SUPABASE_URL` | URL of your Supabase project. |
| `SUPABASE_ANON_KEY` | Publishable (anon) key of the project. |
| `SUPABASE_BUCKET_CORPUS` | Name of the public Storage bucket that holds the gloss corpus (`.json.gz`) and its index, as produced by `subir_corpus_supabase.py` and `generar_indice_corpus.py` in vita-pipeline. |

`env.json` is ignored by git. Nothing project-specific is hard-coded in the sources.

## Running

```bash
flutter pub get
flutter run --dart-define-from-file=env.json
flutter test
```

The PLN endpoint is set in `lib/screens/traductor_screen.dart`.

### Unity avatar

`android/unityLibrary/` is generated from the Unity project (Unity 6000.3.14f1,
*File > Flutter Embed > Export*) and is not versioned. The Unity project and the motion
corpus it plays are not public (see **Data**), so the app builds only after providing your
own export; the text → gloss part works on its own.

### `assets/unity/pausa_deletreo.json`

This asset (declared in `pubspec.yaml`) is the short rest pose the app plays between two
fingerspelled words: two frames of a rest pose with all hand data removed. It was taken
from frame 15 of the team's own recording of the letter C (the fingerspelling alphabet was
recorded by the authors, not taken from the CONADIS dictionary) with
`tools/generar_pausa_deletreo.py` from vita-pipeline:

```bash
python tools/generar_pausa_deletreo.py --fuente C_vertical.json --frame 15 --frames 2 \
       --salida <vita-app>/assets/unity/pausa_deletreo.json
```

## Data

The kinematic corpus (MediaPipe motion records used to animate the avatar) and the videos
of the *Diccionario de Lengua de Señas Ecuatoriana "Gabriel Román"* (CONADIS, 2014) are
**not included** in this or any of the V.I.T.A. repositories, because their redistribution
terms have not been confirmed. They can be requested from the corresponding author
(dcapa4@utmachala.edu.ec).

`assets/unity/resources_glosas.json` is only a list of gloss ids. `assets/unity/pausa_deletreo.json`
(see above) is the only motion data in the repository; it comes from the authors' own
alphabet recordings.

## License

MIT (see `LICENSE`).

## Citation

Capa Arcentales, D. A., Cuenca Yunga, E. F., Valarezo Pardo, M. R., & Honores Tapia, J. A.
(2027). Design and implementation of V.I.T.A.: A prototype for Ecuadorian Sign Language
gloss generation and 3D avatar playback from text and transcribed speech.
*Informática y Sistemas* (in press).
