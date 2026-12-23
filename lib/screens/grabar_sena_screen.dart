import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../vita_theme.dart';

/// Duración máxima de una seña grabada.
const Duration duracionMaxima = Duration(seconds: 15);

/// Cuenta regresiva antes de empezar a grabar, para bajar las manos y quedar
/// quieto un segundo (protocolo de grabación).
const int segundosCuentaRegresiva = 3;

/// Tasa de bits del video: 15 s a 4 Mbps ≈ 7,5 MB, lejos de los 50 MB del bucket.
const int bitrateVideo = 4000000;

/// Solo se graba con el celular en horizontal: en vertical la mano libre entra
/// al cuadro y la seña sale como de dos manos (falso bimanual).
bool orientacionPermiteGrabar(DeviceOrientation o) =>
    o == DeviceOrientation.landscapeLeft || o == DeviceOrientation.landscapeRight;

/// Graba una seña con la cámara y devuelve (Navigator.pop) la ruta del video,
/// o null si el usuario sale sin usarlo.
///
/// La pantalla se bloquea en horizontal solo mientras está abierta; al salir
/// se restaura la orientación de la app. Sin audio: no pide el micrófono.
class GrabarSenaScreen extends StatefulWidget {
  const GrabarSenaScreen({super.key});

  @override
  State<GrabarSenaScreen> createState() => _GrabarSenaScreenState();
}

enum _Fase { iniciando, lista, cuenta, grabando, grabado, error }

class _GrabarSenaScreenState extends State<GrabarSenaScreen> with WidgetsBindingObserver {
  List<CameraDescription> _camaras = const [];
  CameraDescription? _actual;
  CameraController? _ctrl;

  _Fase _fase = _Fase.iniciando;
  String? _error;
  int _cuenta = 0;
  Duration _transcurrido = Duration.zero;
  Timer? _timer;
  String? _rutaVideo;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SystemChrome.setPreferredOrientations(
        [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    _iniciar();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _ctrl?.dispose();
    // Vuelve a la orientación de la app (no fija ninguna).
    SystemChrome.setPreferredOrientations(const []);
    super.dispose();
  }

  // La cámara se libera al pasar a segundo plano y se reabre al volver.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _ctrl;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive) {
      _timer?.cancel();
      _ctrl = null;
      c.dispose();
      if (_fase == _Fase.cuenta || _fase == _Fase.grabando) _fase = _Fase.lista;
    } else if (state == AppLifecycleState.resumed && _actual != null) {
      _abrir(_actual!);
    }
  }

  Future<void> _iniciar() async {
    try {
      _camaras = await availableCameras();
    } on CameraException catch (e) {
      _fallar(_traducir(e));
      return;
    }
    if (_camaras.isEmpty) {
      _fallar('Este celular no tiene cámara disponible.');
      return;
    }
    // Trasera por defecto: suele tener mejor calidad que la frontal. El botón
    // de cambiar cámara sigue disponible.
    final trasera = _camaras.where((c) => c.lensDirection == CameraLensDirection.back);
    await _abrir(trasera.isNotEmpty ? trasera.first : _camaras.first);
  }

  Future<void> _abrir(CameraDescription camara) async {
    final anterior = _ctrl;
    _ctrl = null;
    await anterior?.dispose();
    final c = CameraController(
      camara,
      ResolutionPreset.high,
      enableAudio: false,
      fps: 30,
      videoBitrate: bitrateVideo,
    );
    try {
      await c.initialize();
    } on CameraException catch (e) {
      await c.dispose();
      _fallar(_traducir(e));
      return;
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    // Repinta cuando cambia la orientación física (aviso "gira tu celular").
    c.addListener(() {
      if (mounted) setState(() {});
    });
    setState(() {
      _ctrl = c;
      _actual = camara;
      _fase = _Fase.lista;
      _error = null;
    });
  }

  void _fallar(String mensaje) {
    if (!mounted) return;
    setState(() {
      _fase = _Fase.error;
      _error = mensaje;
    });
  }

  String _traducir(CameraException e) {
    switch (e.code) {
      case 'CameraAccessDenied':
      case 'CameraAccessDeniedWithoutPrompt':
      case 'CameraAccessRestricted':
        return 'VITA no tiene permiso para usar la cámara. Actívalo en los '
            'ajustes del celular (Aplicaciones › VITA › Permisos).';
      default:
        return 'No se pudo abrir la cámara. Cierra otras apps que la estén '
            'usando e inténtalo de nuevo.';
    }
  }

  bool get _enHorizontal {
    final c = _ctrl;
    return c != null && orientacionPermiteGrabar(c.value.deviceOrientation);
  }

  // ── Grabación ────────────────────────────────────────────────────

  void _empezarCuenta() {
    if (_fase != _Fase.lista || !_enHorizontal) return;
    setState(() {
      _fase = _Fase.cuenta;
      _cuenta = segundosCuentaRegresiva;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (_cuenta > 1) {
        setState(() => _cuenta--);
      } else {
        t.cancel();
        _grabar();
      }
    });
  }

  Future<void> _grabar() async {
    final c = _ctrl;
    if (c == null) return;
    try {
      await c.startVideoRecording();
    } on CameraException catch (e) {
      _fallar(_traducir(e));
      return;
    }
    final inicio = DateTime.now();
    setState(() {
      _fase = _Fase.grabando;
      _transcurrido = Duration.zero;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 200), (t) {
      if (!mounted) return t.cancel();
      final d = DateTime.now().difference(inicio);
      if (d >= duracionMaxima) {
        _detener();
      } else {
        setState(() => _transcurrido = d);
      }
    });
  }

  Future<void> _detener() async {
    _timer?.cancel();
    final c = _ctrl;
    if (c == null || !c.value.isRecordingVideo) return;
    try {
      final archivo = await c.stopVideoRecording();
      if (!mounted) return;
      setState(() {
        _rutaVideo = archivo.path;
        _fase = _Fase.grabado;
      });
    } on CameraException catch (e) {
      _fallar(_traducir(e));
    }
  }

  void _cancelarCuenta() {
    _timer?.cancel();
    setState(() => _fase = _Fase.lista);
  }

  Future<void> _repetir() async {
    final ruta = _rutaVideo;
    _rutaVideo = null;
    if (ruta != null) {
      try {
        await File(ruta).delete();
      } catch (_) {}
    }
    if (mounted) setState(() => _fase = _Fase.lista);
  }

  Future<void> _cambiarCamara() async {
    if (_fase != _Fase.lista || _camaras.length < 2 || _actual == null) return;
    final i = _camaras.indexOf(_actual!);
    setState(() => _fase = _Fase.iniciando);
    await _abrir(_camaras[(i + 1) % _camaras.length]);
  }

  Future<void> _salir() async {
    if (_fase == _Fase.grabando) await _detener();
    if (_rutaVideo != null) await _repetir();
    if (mounted) Navigator.pop(context);
  }

  // ── UI ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _vista(),
              if (_fase != _Fase.error && _fase != _Fase.iniciando) ...[
                const IgnorePointer(child: GuiaEncuadre()),
                if (!_enHorizontal && _fase != _Fase.grabado) const _AvisoGirar(),
              ],
              _barraSuperior(),
              _controles(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vista() {
    final c = _ctrl;
    if (_fase == _Fase.error) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(_error ?? 'Error de cámara',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.45)),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(valueColor: AlwaysStoppedAnimation(Colors.white)),
      );
    }
    return Center(child: CameraPreview(c));
  }

  Widget _barraSuperior() {
    final grabando = _fase == _Fase.grabando;
    String fmt(Duration d) => '0:${d.inSeconds.toString().padLeft(2, '0')}';
    return Positioned(
      top: 8,
      left: 8,
      right: 8,
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            tooltip: 'Salir',
            onPressed: _salir,
          ),
          const Spacer(),
          if (grabando)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.red.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text('● ${fmt(_transcurrido)} / ${fmt(duracionMaxima)}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.cameraswitch_rounded, color: Colors.white),
            tooltip: 'Cambiar de cámara',
            onPressed: _fase == _Fase.lista && _camaras.length > 1 ? _cambiarCamara : null,
          ),
        ],
      ),
    );
  }

  Widget _controles() {
    Widget boton(String texto, IconData icono, VoidCallback? accion, {Color? color}) =>
        FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: color ?? VC.primary,
            disabledBackgroundColor: Colors.white24,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          ),
          icon: Icon(icono),
          label: Text(texto),
          onPressed: accion,
        );

    final Widget contenido = switch (_fase) {
      _Fase.lista => boton('Grabar', Icons.fiber_manual_record_rounded,
          _enHorizontal ? _empezarCuenta : null, color: Colors.red.shade700),
      _Fase.cuenta => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$_cuenta',
                style: const TextStyle(color: Colors.white, fontSize: 56, fontWeight: FontWeight.w700)),
            const Text('Manos abajo y quieto',
                style: TextStyle(color: Colors.white, fontSize: 14)),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _cancelarCuenta,
              child: const Text('Cancelar', style: TextStyle(color: Colors.white70)),
            ),
          ],
        ),
      _Fase.grabando => boton('Detener', Icons.stop_rounded, _detener, color: Colors.red.shade700),
      _Fase.grabado => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            boton('Repetir', Icons.replay_rounded, _repetir, color: Colors.white24),
            const SizedBox(width: 12),
            boton('Usar video', Icons.check_rounded,
                () => Navigator.pop(context, _rutaVideo)),
          ],
        ),
      _ => const SizedBox.shrink(),
    };
    return Positioned(left: 0, right: 0, bottom: 16, child: Center(child: contenido));
  }
}

/// Marco de encuadre sobre la vista previa: de la cabeza a la cadera, con las
/// manos en reposo fuera del cuadro.
class GuiaEncuadre extends StatelessWidget {
  const GuiaEncuadre({super.key});

  @override
  Widget build(BuildContext context) {
    const estilo = TextStyle(
      color: Colors.white,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      shadows: [Shadow(blurRadius: 4, color: Colors.black)],
    );
    return CustomPaint(
      painter: const GuiaEncuadrePainter(),
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            Positioned(
              top: c.maxHeight * GuiaEncuadrePainter.arriba - 18,
              left: 0,
              right: 0,
              child: const Center(child: Text('cabeza', style: estilo)),
            ),
            Positioned(
              top: c.maxHeight * GuiaEncuadrePainter.abajo + 4,
              left: 0,
              right: 0,
              child: const Center(
                  child: Text('cadera · manos en reposo fuera del cuadro', style: estilo)),
            ),
          ],
        ),
      ),
    );
  }
}

class GuiaEncuadrePainter extends CustomPainter {
  const GuiaEncuadrePainter();

  /// Bordes del marco como fracción del alto y del ancho de la vista.
  static const double arriba = 0.10, abajo = 0.90, izquierda = 0.28, derecha = 0.72;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final r = Rect.fromLTRB(size.width * izquierda, size.height * arriba,
        size.width * derecha, size.height * abajo);
    // Rectángulo discontinuo.
    const tramo = 10.0, hueco = 6.0;
    void linea(Offset a, Offset b) {
      final total = (b - a).distance;
      final dir = (b - a) / total;
      for (double d = 0; d < total; d += tramo + hueco) {
        canvas.drawLine(a + dir * d, a + dir * math.min(d + tramo, total), p);
      }
    }

    linea(r.topLeft, r.topRight);
    linea(r.topRight, r.bottomRight);
    linea(r.bottomRight, r.bottomLeft);
    linea(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(covariant GuiaEncuadrePainter oldDelegate) => false;
}

class _AvisoGirar extends StatelessWidget {
  const _AvisoGirar();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black.withValues(alpha: 0.6),
      alignment: Alignment.center,
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.screen_rotation_rounded, color: Colors.white, size: 48),
          SizedBox(height: 12),
          Text('Gira tu celular',
              style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700)),
          SizedBox(height: 4),
          Text('La seña se graba con el celular en horizontal.',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
        ],
      ),
    );
  }
}
