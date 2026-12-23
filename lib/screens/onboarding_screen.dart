import 'package:flutter/material.dart';
import '../vita_theme.dart';
import '../vita_settings.dart';
import 'traductor_screen.dart';

class OnboardingScreen extends StatefulWidget {
  final AppSettings settings;
  const OnboardingScreen({super.key, required this.settings});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _pageCtrl = PageController();
  int _page = 0;

  static const _pages = [
    _PageData(
      icon: Icons.sign_language_rounded,
      title: 'Bienvenido a V.I.T.A.',
      body:
          'Video Intérprete Traducción Avatar.\n\nTraduce frases en español a Lengua de Señas Ecuatoriana (LSEC) mediante un avatar 3D en tiempo real.',
    ),
    _PageData(
      icon: Icons.edit_rounded,
      title: 'Escribe o dicta',
      body:
          'Escribe una frase en el campo de texto o usa el micrófono para dictarla.\n\nV.I.T.A. la analiza y genera la secuencia de señas automáticamente.',
    ),
    _PageData(
      icon: Icons.accessibility_new_rounded,
      title: 'El avatar interpreta',
      body:
          'El avatar 3D reproduce cada seña en LSEC.\n\nToca el botón de detener en cualquier momento para cancelar la animación y volver a escribir.',
    ),
  ];

  void _next() {
    if (_page < _pages.length - 1) {
      _pageCtrl.nextPage(
          duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    } else {
      _completar();
    }
  }

  Future<void> _completar() async {
    await widget.settings.setOnboardingCompleto();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      pageBuilder: (ctx, _, _) => TraductorScreen(settings: widget.settings),
      transitionsBuilder: (ctx, anim, _, child) =>
          FadeTransition(opacity: anim, child: child),
      transitionDuration: const Duration(milliseconds: 300),
    ));
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.topRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 8, 0),
                child: TextButton(
                  onPressed: _completar,
                  child: Text(
                    'Omitir',
                    style:
                        TextStyle(color: cs.onSurfaceVariant, fontSize: 14),
                  ),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _pageCtrl,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (_, i) => _OnboardingPage(data: _pages[i]),
              ),
            ),
            const SizedBox(height: 20),
            // Dots
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                _pages.length,
                (i) => AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  width: _page == i ? 22 : 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: _page == i
                        ? VC.primary
                        : cs.onSurfaceVariant.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: VC.primary,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25)),
                    elevation: 0,
                  ),
                  onPressed: _next,
                  child: Text(
                    _page < _pages.length - 1 ? 'Siguiente' : 'Comenzar',
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 36),
          ],
        ),
      ),
    );
  }
}

// ── Data ──────────────────────────────────────────────────────────

class _PageData {
  final IconData icon;
  final String title;
  final String body;
  const _PageData({required this.icon, required this.title, required this.body});
}

// ── Page widget ───────────────────────────────────────────────────

class _OnboardingPage extends StatelessWidget {
  final _PageData data;
  const _OnboardingPage({required this.data});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: [VC.primary, VC.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              boxShadow: [
                BoxShadow(
                  color: VC.primary.withValues(alpha: 0.28),
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: Icon(data.icon, color: Colors.white, size: 54),
          ),
          const SizedBox(height: 38),
          Text(
            data.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: cs.onSurface,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 18),
          Text(
            data.body,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 15,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}
