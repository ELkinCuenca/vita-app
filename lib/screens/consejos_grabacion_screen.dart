import 'package:flutter/material.dart';

import '../vita_theme.dart';
import 'grabar_sena_screen.dart';

/// Consejos antes de grabar una seña. Resumen del protocolo de grabación de
/// vita-pipeline (docs/PROTOCOLO_grabacion.md): lo que hace que el procesador
/// de video acepte la seña y que el avatar la reproduzca bien.
class ConsejosGrabacionScreen extends StatelessWidget {
  const ConsejosGrabacionScreen({super.key});

  static const List<(IconData, String, String)> consejos = [
    (Icons.screen_rotation_rounded, 'Celular en horizontal',
        'Apóyalo o pide a alguien que lo sostenga quieto, de frente a ti.'),
    (Icons.accessibility_new_rounded, 'De la cabeza a la cadera',
        'Que se vean tu cabeza y tus hombros, y que el cuadro termine en la cadera.'),
    (Icons.back_hand_outlined, 'La mano que no usas, fuera del cuadro',
        'Déjala colgando estirada a un lado. Si se ve, el programa cree que la seña es de dos manos.'),
    (Icons.wb_sunny_outlined, 'Buena luz de frente',
        'Nunca con una ventana o una lámpara detrás de ti.'),
    (Icons.wallpaper_rounded, 'Fondo liso',
        'Una pared de un solo color, sin personas que pasen.'),
    (Icons.front_hand_outlined, 'Letras de puño: mano algo girada',
        'En la A, la S, la E, la O… gira la mano unos 20–30° para que la palma no quede de frente.'),
    (Icons.timer_outlined, 'Una seña por video, hasta 15 s',
        'Empieza y termina con las manos abajo, quietas un segundo.'),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Antes de grabar'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                itemCount: consejos.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final (icono, titulo, detalle) = consejos[i];
                  return Container(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: BoxDecoration(
                      color: VitaColors.of(context).cardSurface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icono, color: VC.primary, size: 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(titulo,
                                  style: TextStyle(
                                      color: cs.onSurface,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600)),
                              const SizedBox(height: 3),
                              Text(detalle,
                                  style: TextStyle(
                                      color: cs.onSurfaceVariant,
                                      fontSize: 13,
                                      height: 1.4)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: VC.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.videocam_rounded),
                  label: const Text('Empezar a grabar'),
                  // Devuelve a "Mis glosas" la ruta del video grabado (o null).
                  onPressed: () async {
                    final ruta = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(builder: (_) => const GrabarSenaScreen()),
                    );
                    if (context.mounted) Navigator.pop(context, ruta);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
