import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_embed_unity/flutter_embed_unity.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart';
import 'package:speech_to_text/speech_recognition_result.dart';

import '../config/prototipo_config.dart';
import '../services/corpus_service.dart';
import '../services/glosas_asset.dart';
import '../services/glosas_personales.dart';
import '../services/resaltado_glosas.dart';
import '../services/resolvedor_glosas.dart';
import '../services/unity_protocolo.dart';
import '../vita_theme.dart';
import '../vita_settings.dart';
import 'ajustes_screen.dart';
import 'historial_screen.dart';
import 'traductor_mensajes.dart';

class TraductorScreen extends StatefulWidget {
  final AppSettings settings;
  const TraductorScreen({super.key, required this.settings});

  @override
  State<TraductorScreen> createState() => _TraductorScreenState();
}

class _TraductorScreenState extends State<TraductorScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {

  final _controller = TextEditingController();
  final _focoTexto = FocusNode();
  final _stt = SpeechToText();

  // ── HTTP phase ────────────────────────────────────────────────────
  bool _cargando = false;
  String _estadoCarga = TraductorMensajes.conectando;
  Timer? _coldStartTimer;

  // ── Unity animation phase ─────────────────────────────────────────
  bool _animando = false;
  List<String> _displayGlosas = [];
  int _glosaActiva = -1;           // -1 = ninguna resaltada
  int _siguienteGlosa = 0;         // desde dónde buscar el próximo GLOSA_START
  Map<String, String> _clavesPersonales = const {}; // clave personal → glosa del PLN
  List<String> _noEncontradas = [];
  String? _marcaFrase;             // '?' o '!' según tipo_frase
  String _aviso = '';              // informativo (frase sin señas)
  String _error = '';
  bool _doneFlash = false;
  Timer? _doneTimer;

  // ── STT ───────────────────────────────────────────────────────────
  bool _sttDisponible = false;
  bool _escuchando = false;
  String _msgStt = '';
  String _textoEnVivo = '';        // resultado parcial mientras se graba
  bool _dictadoListo = false;      // texto dictado en el campo, sin enviar
  String _ultimoDictado = '';      // para no pisar correcciones del usuario

  // ── Sync fondo Unity ──────────────────────────────────────────────
  Brightness? _lastSentBrightness;

  // ── Animación botón micrófono ─────────────────────────────────────
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulseAnim;

  bool get _ocupado => _cargando || _animando;

  // ── Corpus en línea ───────────────────────────────────────────────
  // Antes de cada frase, el resolvedor entrega a Unity las glosas personales
  // ("Usar mis señas") y las del corpus en línea (caché o red); lo que no
  // llegue a tiempo sale de Resources.
  final CorpusService _corpus = CorpusService();
  late final ResolvedorGlosas _resolvedor = ResolvedorGlosas(
      corpus: _corpus, personales: PersonalesEnLinea(), assets: AssetsEnApp());

  // ─────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    _pulseAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeOut));
    _controller.addListener(_onTextChanged);
    _initStt();
    // Índice del corpus al abrir; sin red queda la copia en disco.
    _corpus.revalidarIndice().then((_) {}, onError: (_) {});
    // Despierta el PLN (Render gratuito duerme) mientras el usuario escribe;
    // cualquier error se ignora.
    http
        .get(Uri.parse('https://vita-pln-api.onrender.com/health'))
        .timeout(const Duration(seconds: 90))
        .then((_) {}, onError: (_) {});
    WidgetsBinding.instance.addObserver(this);
    widget.settings.addListener(_onSettingsChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      void forceSync() {
        if (!mounted) return;
        _lastSentBrightness = null;
        _syncBgToUnity();
        _enviarVelocidad();
      }
      Future.delayed(const Duration(milliseconds: 300), forceSync);
      Future.delayed(const Duration(milliseconds: 3000), forceSync);
      Future.delayed(const Duration(milliseconds: 8000), forceSync);
    });
  }

  // ── Brightness / Unity background ────────────────────────────────
  Brightness _resolvedBrightness() {
    switch (widget.settings.themeMode) {
      case ThemeMode.light:
        return Brightness.light;
      case ThemeMode.dark:
        return Brightness.dark;
      case ThemeMode.system:
        return WidgetsBinding.instance.platformDispatcher.platformBrightness;
    }
  }

  double _toLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4).toDouble();

  void _syncBgToUnity() {
    final brightness = _resolvedBrightness();
    if (brightness == _lastSentBrightness) return;
    _lastSentBrightness = brightness;
    _sendBgToUnity(brightness);
  }

  // Fondo de la vista del avatar en tema oscuro: neutro claro para que el
  // traje azul marino y la piel contrasten. El resto de la UI no cambia.
  static const _bgAvatarOscuro = Color(0xFFC9D2CD);

  void _sendBgToUnity(Brightness brightness) {
    final c = brightness == Brightness.dark ? _bgAvatarOscuro : VC.bgLight;
    final r = _toLinear(c.r);
    final g = _toLinear(c.g);
    final b = _toLinear(c.b);
    final msg =
        '${r.toStringAsFixed(6)},${g.toStringAsFixed(6)},${b.toStringAsFixed(6)},1.0';
    sendToUnity('TraductorAPI', 'SetBackgroundColor', msg);
  }

  void _onSettingsChanged() {
    _syncBgToUnity();
    if (mounted) setState(() {});
  }

  @override
  void didChangePlatformBrightness() => _syncBgToUnity();

  void _onTextChanged() => setState(() {});

  // ── STT ───────────────────────────────────────────────────────────
  Future<void> _initStt() async {
    final disponible = await _stt.initialize(
      onError: (error) {
        if (!mounted) return;
        _terminarDictado(_textoEnVivo);
        if (error.errorMsg != 'error_speech_timeout' &&
            error.errorMsg != 'error_no_match') {
          setState(() => _msgStt = _mensajeError(error.errorMsg));
        }
      },
      onStatus: (status) {
        if (!mounted) return;
        if (status == 'done' || status == 'notListening') {
          _terminarDictado(_textoEnVivo);
        }
      },
    );
    if (disponible) {
      final locales = await _stt.locales();
      final ids = locales.map((l) => l.localeId).toList();
      final elegido = ids.firstWhere(
        (id) => id == 'es_EC',
        orElse: () => ids.firstWhere(
          (id) => id == 'es_419',
          orElse: () => ids.firstWhere(
            (id) => id.startsWith('es'),
            orElse: () => '',
          ),
        ),
      );
      widget.settings.initFromStt(ids, elegido);
      setState(() => _sttDisponible = true);
    }
  }

  void _startPulse() => _pulseCtrl.repeat();
  void _stopPulse() {
    _pulseCtrl.stop();
    _pulseCtrl.reset();
  }

  // Flujo del dictado: al tocar el micrófono se cierra el teclado; mientras
  // graba, el texto en vivo va en _textoEnVivo (no en el TextField, para que
  // no salte con cada resultado parcial) y el botón dice "Detener". Al detener
  // (o por silencio) el texto pasa al campo y el botón dice "Enviar"; no se
  // traduce solo. Tocar el texto abre el teclado para corregirlo.
  Future<void> _escuchar() async {
    if (_ocupado) return;
    if (!_sttDisponible) {
      setState(() =>
          _msgStt = 'Reconocimiento de voz no disponible en este dispositivo.');
      return;
    }
    HapticFeedback.mediumImpact();
    if (_escuchando) {
      await _detenerDictado();
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _escuchando = true;
      _textoEnVivo = '';
      _dictadoListo = false;
      _msgStt = 'Escuchando…';
    });
    _startPulse();
    await _stt.listen(
      onResult: (SpeechRecognitionResult result) {
        if (!mounted) return;
        final texto = result.recognizedWords;
        if (_escuchando) setState(() => _textoEnVivo = texto);
        if (result.finalResult) _terminarDictado(texto);
      },
      listenOptions: SpeechListenOptions(
        localeId: widget.settings.localeId,
        listenFor: const Duration(seconds: 30),
        pauseFor: const Duration(seconds: 3),
        cancelOnError: false,
        partialResults: true,
      ),
    );
  }

  Future<void> _detenerDictado() async {
    final texto = _textoEnVivo;
    await _stt.stop();
    _terminarDictado(texto);
  }

  /// Cierra el dictado con [texto] y lo deja en el campo, listo para enviar.
  /// El resultado final puede llegar después de "Detener": entonces reemplaza
  /// al parcial, salvo que el usuario ya haya corregido el texto.
  void _terminarDictado(String texto) {
    if (!mounted) return;
    final enCurso = _escuchando;
    final sinTocar = _dictadoListo && _controller.text == _ultimoDictado;
    if (!enCurso && !sinTocar) return;
    if (enCurso) {
      HapticFeedback.lightImpact();
      _stopPulse();
    }
    setState(() {
      _escuchando = false;
      _textoEnVivo = '';
      _msgStt = '';
      if (texto.trim().isNotEmpty) {
        _ultimoDictado = texto;
        _dictadoListo = true;
        _controller.text = texto;
        _controller.selection =
            TextSelection.collapsed(offset: _controller.text.length);
      }
    });
  }

  String _mensajeError(String code) {
    switch (code) {
      case 'error_permission':
        return 'Permiso de micrófono denegado. Habilítalo en Ajustes.';
      case 'error_audio':
        return 'Error de audio. Verifica que el micrófono funcione.';
      case 'error_network':
        return 'Sin conexión. El reconocimiento de voz requiere internet.';
      case 'error_server':
        return 'Error del servidor de reconocimiento. Reintenta.';
      default:
        return 'Error STT: $code';
    }
  }

  // ── Traducir ──────────────────────────────────────────────────────
  Future<void> _traducir() async {
    final texto = _controller.text.trim();
    if (texto.isEmpty || _ocupado) return;

    // Con el teclado cerrado el avatar se ve entero (su vista no se mueve).
    FocusManager.instance.primaryFocus?.unfocus();
    _dictadoListo = false;
    HapticFeedback.mediumImpact();
    _coldStartTimer?.cancel();

    setState(() {
      _cargando = true;
      _estadoCarga = TraductorMensajes.conectando;
      _error = '';
      _aviso = '';
      _marcaFrase = null;
      _displayGlosas = [];
      _noEncontradas = [];
      _doneFlash = false;
      _msgStt = '';
    });

    // Aviso de cold-start de Render si la respuesta tarda
    _coldStartTimer = Timer(TraductorMensajes.esperaDespertar, () {
      if (mounted && _cargando) {
        setState(() => _estadoCarga = TraductorMensajes.despertando);
      }
    });

    final tEnviar = DateTime.now().millisecondsSinceEpoch;
    if (PrototipoConfig.medicion) {
      debugPrint('[VITA-MEDICION] ENVIAR t=$tEnviar');
    }
    try {
      final respuesta = await http
          .post(
            Uri.parse('https://vita-pln-api.onrender.com/traducir'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'texto': texto}),
          )
          .timeout(const Duration(seconds: 90));
      if (PrototipoConfig.medicion) {
        debugPrint('[VITA-MEDICION] PLN '
            'ms=${DateTime.now().millisecondsSinceEpoch - tEnviar} '
            'status=${respuesta.statusCode} bytes=${respuesta.bodyBytes.length}');
      }

      if (respuesta.statusCode == 200) {
        final data = jsonDecode(respuesta.body) as Map<String, dynamic>;
        final noEncontradas =
            (data['no_encontradas'] as List?)?.cast<String>() ?? [];

        final List<String> csvTokens = [];
        final List<String> displayParts = [];

        if (data.containsKey('tokens')) {
          for (final tok in (data['tokens'] as List)) {
            final t = tok['t'] as String;
            final v = tok['v'];
            if (t == 'glosa') {
              final glosa = v as String;
              csvTokens.add(glosa);
              displayParts.add(glosa);
            } else if (t == 'deletreo') {
              final letras = (v as List).cast<String>();
              // Pausa antes de cada palabra deletreada, salvo si abre la frase:
              // separa las palabras y su VITA_GLOSA_START resalta el chip.
              if (csvTokens.isNotEmpty) csvTokens.add(glosaPausaDeletreo);
              for (final letra in letras) { csvTokens.add('LETRA:$letra'); }
              final src = tok['src'] as String? ?? letras.join('');
              displayParts.add('[$src]');
            }
          }
        } else {
          final glosas = (data['glosas'] as List).cast<String>();
          csvTokens.addAll(glosas);
          displayParts.addAll(glosas);
        }

        setState(() {
          _displayGlosas = displayParts;
          _noEncontradas = noEncontradas;
          _marcaFrase =
              TraductorMensajes.marcaTipoFrase(data['tipo_frase'] as String?);
          _glosaActiva = displayParts.isNotEmpty ? 0 : -1;
          _siguienteGlosa = inicioBusqueda(displayParts);
          if (displayParts.isEmpty) _aviso = TraductorMensajes.sinSenas;
        });

        if (csvTokens.isNotEmpty) {
          widget.settings.addToHistorial(HistorialEntry(
            texto: texto,
            glosas: displayParts,
            timestamp: DateTime.now(),
          ));

          // Señas del corpus en línea antes de reproducir (tope de 8 s).
          setState(() => _estadoCarga = TraductorMensajes.cargandoSenas);
          final resolucion = await _resolvedor.resolver(csvTokens,
              usarPersonales: widget.settings.usarMisSenas);
          for (final envio in resolucion.envios) {
            sendToUnity(UnityProtocolo.objetoUnity, UnityProtocolo.metodoMensaje,
                envio.mensaje);
          }
          // Las glosas personales van con su clave en lugar de la del PLN.
          final glosasCSV = resolucion.tokens.join(',');
          _clavesPersonales = resolucion.claves;

          final t0 = DateTime.now().millisecondsSinceEpoch;
          debugPrint(
              '[VITA-TIMING] Flutter T_0 ${t0}ms — sendToUnity: $glosasCSV '
              '(resolver ${resolucion.duracion.inMilliseconds}ms, '
              '${resolucion.envios.length} GZ${resolucion.tiempoAgotado ? ', tiempo agotado' : ''})');
          setState(() => _animando = true);
          _enviarVelocidad();
          sendToUnity('TraductorAPI', 'RecibirGlosasDesdeFlutter', glosasCSV);
          _resolvedor.marcarEnvio();
          final t1 = DateTime.now().millisecondsSinceEpoch;
          debugPrint(
              '[VITA-TIMING] Flutter T_1 ${t1}ms — sendToUnity returned, delta=${t1 - t0}ms');
        }
      } else {
        final cuerpo = respuesta.body;
        debugPrint('[VITA] PLN respondió ${respuesta.statusCode}'
            ' (x-render-routing: ${respuesta.headers['x-render-routing'] ?? '-'}): '
            '${cuerpo.length > 200 ? cuerpo.substring(0, 200) : cuerpo}');
        setState(() =>
            _error = TraductorMensajes.errorDeEstado(respuesta.statusCode));
      }
    } on TimeoutException {
      setState(() => _error =
          'Sin respuesta del PLN (>90 s). El servidor puede estar iniciándose — reintenta en 30 s.');
    } catch (e) {
      debugPrint('[VITA] Error en /traducir: $e');
      setState(() => _error = TraductorMensajes.errorDePeticion(e));
    } finally {
      _coldStartTimer?.cancel();
      setState(() => _cargando = false);
    }
  }

  // ── Velocidad ─────────────────────────────────────────────────────
  // Unity (TraductorAPI.SetVelocidad) la aplica con Time.timeScale, también a
  // la frase en curso. Se reenvía al arrancar, con UNITY_READY y antes de cada
  // frase, por si Unity se reinició.
  void _enviarVelocidad() => sendToUnity('TraductorAPI', 'SetVelocidad',
      widget.settings.velocidad.toStringAsFixed(2));

  Future<void> _ciclarVelocidad() async {
    HapticFeedback.selectionClick();
    await widget.settings.ciclarVelocidad();
    _enviarVelocidad();
  }

  void _cancelarAnimacion() {
    sendToUnity('TraductorAPI', 'CancelarSecuencia', '');
    setState(() {
      _animando = false;
      _glosaActiva = -1;
    });
  }

  void _usarHistorial(String texto) {
    if (_ocupado) return;
    _controller.text = texto;
    _controller.selection =
        TextSelection.fromPosition(TextPosition(offset: texto.length));
    setState(() {});
    _traducir();
  }

  // ── Mensajes desde Unity ──────────────────────────────────────────
  void _onUnityMsg(String msg) {
    if (msg.startsWith('[VITA-TIMING]')) debugPrint(msg);
    // Tiempos de GZ, inicio de cada glosa, fin de frase y reinicio de Unity.
    _resolvedor.mensajeUnity(msg);
    if (msg == 'UNITY_READY') {
      _enviarVelocidad();
      return;
    }

    // Señal de qué glosa empieza a animarse (por nombre; se busca por posición)
    if (msg.startsWith('VITA_GLOSA_START:')) {
      if (!_animando) return;
      final anunciada = msg.substring(17).trim().toUpperCase();
      final idx = anunciada == glosaPausaDeletreo
          ? posicionDeletreoSiguiente(_displayGlosas, _siguienteGlosa)
          : posicionGlosaIniciada(_displayGlosas,
              _clavesPersonales[anunciada] ?? anunciada, _siguienteGlosa);
      if (idx >= 0 && mounted) {
        setState(() {
          _glosaActiva = idx;
          _siguienteGlosa = idx + 1;
        });
      }
      return;
    }

    // Animación completa
    if (msg == 'VITA_ANIMATION_DONE') {
      _doneTimer?.cancel();
      HapticFeedback.lightImpact();
      if (mounted) {
        setState(() {
          _animando = false;
          _glosaActiva = -1;
          _doneFlash = true;
        });
        _doneTimer = Timer(const Duration(milliseconds: 1400), () {
          if (mounted) setState(() => _doneFlash = false);
        });
      }
    }
  }

  @override
  void dispose() {
    _coldStartTimer?.cancel();
    _doneTimer?.cancel();
    _corpus.cerrar();
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    _controller.removeListener(_onTextChanged);
    _controller.dispose();
    _focoTexto.dispose();
    _stt.stop();
    _pulseCtrl.dispose();
    super.dispose();
  }

  // ── Build ─────────────────────────────────────────────────────────
  // La vista de Unity (un AndroidView) no cambia de tamaño nunca: cada cambio
  // reinicia su superficie (InitializeOrResetSwapChain), y con el teclado eso
  // pasaba en cada frame de su animación. El teclado tapa la parte baja de la
  // vista; solo la barra de entrada, que es Flutter, sube por encima de él.
  // Por eso el panel inferior tiene alto fijo y el margen inferior sale de
  // viewPadding (SafeArea usa padding, que se pierde al abrirse el teclado).
  // Con navegación por gestos, Android añade la barra de navegación (45 px en
  // el Redmi) a viewPadding solo mientras el teclado está abierto, y lo hace un
  // frame antes de que viewInsets deje de ser 0. Por eso el margen se congela
  // mientras el campo de texto tiene el foco (lo gana al tocarlo, antes de
  // cualquier cambio de insets) o el teclado está abierto.
  // El error y las palabras sin seña van en un aviso flotante sobre el borde
  // inferior de la vista de Unity: no reservan espacio ni la redimensionan.
  static const double _altoFilaPrincipal = 44;
  static const double _altoFilaHistorial = 36;
  static const double _altoBarra = 80;
  double? _margenSinTeclado;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final esquina = widget.settings.esquinaVelocidad;
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    if ((teclado == 0 && !_focoTexto.hasFocus) || _margenSinTeclado == null) {
      _margenSinTeclado = MediaQuery.viewPaddingOf(context).bottom;
    }
    final margenInferior = _margenSinTeclado!;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            Column(
              children: [
                _TopBar(onSettings: _abrirAjustes, onHistorial: _abrirHistorial),
                Expanded(
                  child: Stack(
                    children: [
                      // Tocar el avatar cierra el teclado. Listener recibe el
                      // toque sin competir con la vista de Unity por el gesto.
                      Positioned.fill(
                        child: Listener(
                          onPointerDown: (_) =>
                              FocusManager.instance.primaryFocus?.unfocus(),
                          child: EmbedUnity(onMessageFromUnity: _onUnityMsg),
                        ),
                      ),
                      Positioned(
                        left: 12,
                        right: 12,
                        // Con el botón de velocidad abajo, el aviso va encima.
                        bottom: esquina.arriba ? 8 : 8 + 40 + 8,
                        child: IgnorePointer(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: _avisoEstado(context),
                          ),
                        ),
                      ),
                      // Botón de velocidad: esquina fija (Ajustes), no arrastrable.
                      Positioned(
                        top: esquina.arriba ? 8 : null,
                        bottom: esquina.arriba ? null : 8,
                        left: esquina.izquierda ? 8 : null,
                        right: esquina.izquierda ? null : 8,
                        child: _BotonVelocidad(
                          velocidad: widget.settings.velocidad,
                          onTap: _ciclarVelocidad,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(height: 1, color: cs.outline),
                _buildBottomSection(context),
                SizedBox(height: margenInferior),
              ],
            ),
            Positioned(
              bottom: 10 + max(margenInferior, teclado),
              left: 10,
              right: 10,
              child: _FloatingInputBar(
                controller: _controller,
                focoTexto: _focoTexto,
                escuchando: _escuchando,
                textoEnVivo: _textoEnVivo,
                dictadoListo: _dictadoListo,
                cargando: _cargando,
                animando: _animando,
                doneFlash: _doneFlash,
                pulseAnim: _pulseAnim,
                onMic: _escuchar,
                onDetener: _detenerDictado,
                onEnviar: _traducir,
                onCancelar: _cancelarAnimacion,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSection(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: _altoFilaPrincipal,
          child: Align(
              alignment: Alignment.centerLeft,
              child: _filaPrincipal(context)),
        ),
        SizedBox(
          height: _altoFilaHistorial,
          child: widget.settings.historial.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: _MiniHistorial(
                    historial: widget.settings.historial
                        .take(4)
                        .map((e) => e.texto)
                        .toList(),
                    onTap: _usarHistorial,
                  ),
                ),
        ),
        // Espacio para la barra flotante
        const SizedBox(height: _altoBarra),
      ],
    );
  }

  /// Estado de carga, franja de glosas, aviso, mensaje del STT o indicación.
  Widget _filaPrincipal(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (_cargando) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: VC.primary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(_estadoCarga,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          ),
        ]),
      );
    }
    if (_displayGlosas.isNotEmpty) {
      return _GlosasSlide(
          glosas: _displayGlosas,
          glosaActiva: _glosaActiva,
          marca: _marcaFrase);
    }
    if (_aviso.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Icon(Icons.info_outline_rounded,
              size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Expanded(
            child: Text(_aviso,
                style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          ),
        ]),
      );
    }
    if (_msgStt.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Text(_msgStt,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        'Escribe o dicta una frase en español',
        style: TextStyle(
          color: cs.onSurfaceVariant.withValues(alpha: 0.55),
          fontSize: 13,
          fontStyle: FontStyle.italic,
        ),
      ),
    );
  }

  /// Aviso flotante sobre el borde inferior del avatar: el error (tiene
  /// prioridad) o las palabras sin seña; nada si no hay ninguno.
  Widget _avisoEstado(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final IconData icono;
    final Color color;
    final String texto;
    final int lineas;
    if (_error.isNotEmpty) {
      icono = Icons.error_outline_rounded;
      color = cs.error;
      texto = _error;
      lineas = 2;
    } else if (_noEncontradas.isNotEmpty) {
      icono = Icons.warning_amber_rounded;
      color = oscuro ? Colors.orange.shade300 : Colors.orange.shade800;
      texto = 'Sin seña disponible todavía: ${_noEncontradas.join(', ')}';
      lineas = 1;
    } else {
      return const SizedBox.shrink(key: ValueKey('sin-aviso'));
    }
    return Container(
      key: ValueKey(texto),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: VitaColors.of(context).cardSurface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: oscuro ? 0.4 : 0.12),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icono, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            texto,
            style: TextStyle(color: color, fontSize: 13),
            maxLines: lineas,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }

  Future<void> _abrirHistorial() async {
    final texto = await Navigator.push<String>(
      context,
      PageRouteBuilder(
        pageBuilder: (context2, anim, secondary) =>
            HistorialScreen(settings: widget.settings),
        transitionsBuilder: (context2, anim, secondary, child) =>
            FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeIn),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 220),
      ),
    );
    if (texto != null && mounted) _usarHistorial(texto);
  }

  void _abrirAjustes() {
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context2, anim, secondary) =>
            AjustesScreen(settings: widget.settings),
        transitionsBuilder: (context2, anim, secondary, child) => FadeTransition(
          opacity: CurvedAnimation(parent: anim, curve: Curves.easeIn),
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 220),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════
// Widgets
// ══════════════════════════════════════════════════════════════════

// ── Barra superior ────────────────────────────────────────────────
class _TopBar extends StatelessWidget {
  final VoidCallback onSettings;
  final VoidCallback? onHistorial;
  const _TopBar({required this.onSettings, this.onHistorial});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 14),
            child: Text(
              'V.I.T.A.',
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w600,
                letterSpacing: 3,
              ),
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (onHistorial != null)
                IconButton(
                  icon: Icon(Icons.history_rounded, color: color, size: 22),
                  tooltip: 'Historial',
                  onPressed: onHistorial,
                ),
              IconButton(
                icon: Icon(Icons.tune_rounded, color: color, size: 22),
                tooltip: 'Ajustes',
                onPressed: onSettings,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── Slide de glosas ───────────────────────────────────────────────
class _GlosasSlide extends StatefulWidget {
  final List<String> glosas;
  final int glosaActiva; // -1 = ninguna resaltada
  final String? marca;   // '?' o '!' al final, según tipo_frase

  const _GlosasSlide(
      {required this.glosas, required this.glosaActiva, this.marca});

  @override
  State<_GlosasSlide> createState() => _GlosasSlideState();
}

class _GlosasSlideState extends State<_GlosasSlide> {
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(_GlosasSlide old) {
    super.didUpdateWidget(old);
    if (widget.glosaActiva >= 0 &&
        widget.glosaActiva != old.glosaActiva) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        final target =
            (widget.glosaActiva * 96.0 - 40.0).clamp(
                0.0, _scroll.position.maxScrollExtent);
        _scroll.animateTo(target,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut);
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // No activas: onSurfaceVariant sin transparencia (6,3:1 en ambos temas;
    // antes, con alfa 0,42, ~2:1). Activa: primary en tema claro (5,9:1); en
    // oscuro primary da 3,0:1 y quedaría por debajo de las no activas, así que
    // se usa un verde más claro de la misma familia (7,8:1).
    final activa = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF52B788)
        : VC.primary;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: widget.glosas.length + (widget.marca != null ? 1 : 0),
        separatorBuilder: (_, i) => i == widget.glosas.length - 1
            ? const SizedBox(width: 6)
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Center(
                  child: Text(
                    '·',
                    style: TextStyle(
                      color: cs.onSurfaceVariant.withValues(alpha: 0.22),
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
        itemBuilder: (_, i) {
          if (i == widget.glosas.length) {
            return Center(
              child: Text(
                widget.marca!,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurfaceVariant,
                ),
              ),
            );
          }
          final active = i == widget.glosaActiva;
          return Center(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: TextStyle(
                fontSize: active ? 15 : 13,
                fontWeight:
                    active ? FontWeight.w700 : FontWeight.w400,
                color: active ? activa : cs.onSurfaceVariant,
                letterSpacing: active ? 0.4 : 0,
              ),
              child: Text(widget.glosas[i]),
            ),
          );
        },
      ),
    );
  }
}

// ── Mini historial ────────────────────────────────────────────────
class _MiniHistorial extends StatelessWidget {
  final List<String> historial;
  final ValueChanged<String> onTap;

  const _MiniHistorial(
      {required this.historial, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 30,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        itemCount: historial.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (_, i) => GestureDetector(
          onTap: () => onTap(historial[i]),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 150),
            padding: const EdgeInsets.symmetric(
                horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: cs.onSurface.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: cs.outline.withValues(alpha: 0.5),
                  width: 0.8),
            ),
            child: Text(
              historial[i],
              style:
                  TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }
}

// ── Barra de input flotante ───────────────────────────────────────
class _FloatingInputBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focoTexto;
  final bool escuchando;
  final bool cargando;
  final bool animando;
  final bool doneFlash;
  final Animation<double> pulseAnim;
  final String textoEnVivo;
  final bool dictadoListo;
  final VoidCallback onMic;
  final VoidCallback onDetener;
  final VoidCallback onEnviar;
  final VoidCallback onCancelar;

  const _FloatingInputBar({
    required this.controller,
    required this.focoTexto,
    required this.escuchando,
    required this.textoEnVivo,
    required this.dictadoListo,
    required this.cargando,
    required this.animando,
    required this.doneFlash,
    required this.pulseAnim,
    required this.onMic,
    required this.onDetener,
    required this.onEnviar,
    required this.onCancelar,
  });

  bool get _ocupado => cargando || animando;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final borderColor = doneFlash
        ? Colors.green.shade400
        : cs.outline.withValues(alpha: _ocupado ? 0.38 : 1.0);
    final borderWidth = doneFlash ? 1.8 : 1.0;

    return AnimatedOpacity(
      opacity: _ocupado ? 0.62 : 1.0,
      duration: const Duration(milliseconds: 200),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        decoration: BoxDecoration(
          color: VitaColors.of(context).cardSurface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: borderColor, width: borderWidth),
          boxShadow: [
            BoxShadow(
              color: Colors.black
                  .withValues(alpha: isDark ? 0.45 : 0.10),
              blurRadius: 24,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Row(
          children: [
            _MicButton(
              escuchando: escuchando,
              cargando: _ocupado,
              pulseAnim: pulseAnim,
              onTap: _ocupado ? () {} : onMic,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: escuchando
                  // Texto en vivo: caja de alto fijo que muestra el final del
                  // texto (2 líneas), para que no salte con cada palabra.
                  ? SizedBox(
                      height: 40,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: SingleChildScrollView(
                          reverse: true,
                          physics: const NeverScrollableScrollPhysics(),
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            textoEnVivo.isEmpty ? 'Escuchando…' : textoEnVivo,
                            style: TextStyle(
                              color: textoEnVivo.isEmpty
                                  ? VC.primary
                                  : cs.onSurface,
                              fontSize: textoEnVivo.isEmpty ? 14 : 15,
                            ),
                          ),
                        ),
                      ),
                    )
                  : TextField(
                      controller: controller,
                      focusNode: focoTexto,
                      readOnly: _ocupado,
                      style: TextStyle(color: cs.onSurface, fontSize: 15),
                      decoration: InputDecoration(
                        hintText: cargando
                            ? 'Conectando…'
                            : animando
                                ? 'Animando…'
                                : 'Escribe aquí…',
                        hintStyle: TextStyle(
                          color: _ocupado
                              ? cs.onSurfaceVariant.withValues(alpha: 0.4)
                              : cs.onSurfaceVariant,
                          fontSize: 14,
                        ),
                        border: InputBorder.none,
                        filled: false,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 8),
                      ),
                      textInputAction: TextInputAction.send,
                      onSubmitted: _ocupado ? null : (_) => onEnviar(),
                    ),
            ),
            // Botón derecho: cancelar (durante animación), detener el
            // dictado, enviar el texto dictado o enviar lo escrito
            if (animando)
              GestureDetector(
                onTap: onCancelar,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: cs.errorContainer,
                  ),
                  child:
                      Icon(Icons.stop_rounded, color: cs.error, size: 20),
                ),
              )
            else if (escuchando)
              _BotonTexto(
                etiqueta: 'Detener',
                icono: Icons.stop_rounded,
                fondo: cs.errorContainer,
                color: cs.error,
                onTap: onDetener,
              )
            else
              ValueListenableBuilder(
                valueListenable: controller,
                builder: (_, value, _) {
                  if (value.text.isEmpty || cargando) {
                    return const SizedBox(width: 40);
                  }
                  if (dictadoListo) {
                    return _BotonTexto(
                      etiqueta: 'Enviar',
                      icono: Icons.arrow_upward_rounded,
                      fondo: VC.primary,
                      color: Colors.white,
                      onTap: onEnviar,
                    );
                  }
                  return GestureDetector(
                    onTap: onEnviar,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          colors: [VC.primary, VC.secondary],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Icon(Icons.arrow_upward_rounded,
                          color: Colors.white, size: 20),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

// ── Botón de velocidad (sobre la vista del avatar) ────────────────
class _BotonVelocidad extends StatelessWidget {
  final double velocidad;
  final VoidCallback onTap;

  const _BotonVelocidad({required this.velocidad, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final texto = TraductorMensajes.velocidad(velocidad);
    return Semantics(
      button: true,
      label: 'Velocidad $texto. Toca para cambiarla',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          constraints: const BoxConstraints(minWidth: 56),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: VitaColors.of(context).cardSurface.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: cs.outline),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: oscuro ? 0.4 : 0.12),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.speed_rounded, size: 18, color: cs.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(texto,
                style: TextStyle(
                    color: cs.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

// ── Botón con texto ("Detener" / "Enviar" del dictado) ────────────
class _BotonTexto extends StatelessWidget {
  final String etiqueta;
  final IconData icono;
  final Color fondo;
  final Color color;
  final VoidCallback onTap;

  const _BotonTexto({
    required this.etiqueta,
    required this.icono,
    required this.fondo,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiqueta,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: fondo,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icono, color: color, size: 18),
            const SizedBox(width: 4),
            Text(etiqueta,
                style: TextStyle(
                    color: color, fontSize: 14, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

// ── Botón de micrófono ────────────────────────────────────────────
class _MicButton extends StatelessWidget {
  final bool escuchando;
  final bool cargando;
  final Animation<double> pulseAnim;
  final VoidCallback onTap;

  const _MicButton({
    required this.escuchando,
    required this.cargando,
    required this.pulseAnim,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: cargando ? null : onTap,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (escuchando)
            AnimatedBuilder(
              animation: pulseAnim,
              builder: (_, _) {
                final radius = 24.0 + 18 * pulseAnim.value;
                final opacity = 0.55 * (1 - pulseAnim.value);
                return Container(
                  width: radius * 2,
                  height: radius * 2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        VC.primary.withValues(alpha: opacity),
                        VC.secondary.withValues(alpha: 0),
                      ],
                    ),
                  ),
                );
              },
            ),
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: escuchando
                  ? const LinearGradient(
                      colors: [VC.primary, VC.secondary],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : null,
              color: escuchando ? null : cs.surface,
              border: escuchando
                  ? null
                  : Border.all(color: cs.outline, width: 1.5),
            ),
            child: Icon(
              escuchando ? Icons.mic_rounded : Icons.mic_none_rounded,
              color: escuchando ? Colors.white : cs.onSurfaceVariant,
              size: 22,
            ),
          ),
        ],
      ),
    );
  }
}
