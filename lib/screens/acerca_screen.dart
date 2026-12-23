import 'package:flutter/material.dart';
import '../vita_theme.dart';

class AcercaScreen extends StatelessWidget {
  const AcercaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Acerca de V.I.T.A.'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 32, 24, 48),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Logo
            Container(
              width: 88,
              height: 88,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [VC.primary, VC.secondary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: const Icon(
                Icons.sign_language_rounded,
                color: Colors.white,
                size: 44,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'V.I.T.A.',
              style: TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w800,
                color: cs.onSurface,
                letterSpacing: 8,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Video Intérprete Traducción Avatar',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: cs.onSurfaceVariant,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: VC.primary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: VC.primary.withValues(alpha: 0.25)),
              ),
              child: const Text(
                'Versión 1.0.1',
                style: TextStyle(
                  fontSize: 12,
                  color: VC.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 36),
            _InfoCard(
              icon: Icons.school_outlined,
              title: 'Institución',
              body:
                  'Universidad Técnica de Machala\nFacultad de Ingeniería Civil',
            ),
            const SizedBox(height: 14),
            _InfoCard(
              icon: Icons.accessibility_new_rounded,
              title: 'Propósito',
              body:
                  'V.I.T.A. traduce frases en español a Lengua de Señas Ecuatoriana (LSEC) mediante un avatar 3D, promoviendo la accesibilidad e inclusión de la comunidad sorda.',
            ),
            const SizedBox(height: 14),
            _InfoCard(
              icon: Icons.build_outlined,
              title: 'Tecnologías',
              body:
                  'Motor de animación: Unity 6 + MediaPipe\nPLN: spaCy — Vocabulario LSEC propio (4 700+ glosas)\nApp: Flutter',
            ),
            const SizedBox(height: 14),
            _InfoCard(
              icon: Icons.handshake_outlined,
              title: 'Proyecto de titulación',
              body:
                  'Desarrollado como trabajo de titulación en la Universidad Técnica de Machala, 2026.',
            ),
            const SizedBox(height: 36),
            Text(
              '© 2026 Universidad Técnica de Machala',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: cs.onSurfaceVariant.withValues(alpha: 0.45),
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  const _InfoCard({required this.icon, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: VitaColors.of(context).cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: VC.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 18, color: VC.primary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: cs.onSurface,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  body,
                  style: TextStyle(
                    color: cs.onSurfaceVariant,
                    fontSize: 13,
                    height: 1.55,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
