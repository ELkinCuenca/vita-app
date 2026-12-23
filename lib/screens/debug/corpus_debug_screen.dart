import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../../services/corpus_service.dart';
import '../../vita_theme.dart';

/// Banco de pruebas del corpus remoto. Solo accesible en modo debug.
///
/// Descarga las glosas de una frase y mide por separado índice, descarga,
/// aciertos de caché y gunzip. No envía nada a Unity: sirve para tener
/// números del dispositivo antes de conectar el flujo a `_traducir`.
///
/// Cada medición sale también por consola con el prefijo [VITA-TIMING].
class CorpusDebugScreen extends StatefulWidget {
  const CorpusDebugScreen({super.key, this.corpus, this.tipoRed});

  /// Para tests; por defecto usa la caché real de la app.
  final CorpusService? corpus;

  /// Para tests; por defecto [detectarTipoRed].
  final Future<String> Function()? tipoRed;

  /// `wifi`, `datos` o `?`, deducido del nombre de las interfaces activas.
  ///
  /// Es una heurística sin permisos ni dependencias: en Android la wifi es
  /// `wlan*` y los datos móviles `rmnet*` (Qualcomm), `ccmni*` (MediaTek) o
  /// `pdp*`. Con ambas activas gana wifi, que es la ruta por defecto.
  static Future<String> detectarTipoRed() async {
    try {
      final nombres = [
        for (final i in await NetworkInterface.list()) i.name.toLowerCase(),
      ];
      if (nombres.any((n) => n.startsWith('wlan'))) return 'wifi';
      if (nombres.any((n) =>
          n.startsWith('rmnet') ||
          n.startsWith('ccmni') ||
          n.startsWith('pdp'))) {
        return 'datos';
      }
    } catch (_) {
      // Sin acceso a las interfaces: desconocido.
    }
    return '?';
  }

  @override
  State<CorpusDebugScreen> createState() => _CorpusDebugScreenState();
}

enum _Entrada { frase, glosas }

class _CorpusDebugScreenState extends State<CorpusDebugScreen> {
  static const _urlPln = 'https://vita-pln-api.onrender.com/traducir';
  static const _ejemplos = {
    _Entrada.frase: 'Voy al banco más tarde',
    _Entrada.glosas: 'BANCO,ABOGADO,MAS,LETRA:A',
  };

  late final CorpusService _corpus = widget.corpus ?? CorpusService();
  final _texto = TextEditingController(text: _ejemplos[_Entrada.frase]);
  final _log = <String>[];
  final _resumenes = <_Resumen>[];
  final _scroll = ScrollController();

  _Entrada _entrada = _Entrada.frase;
  bool _ocupado = false;
  String _estadoIndice = 'sin cargar';
  String _estadoCache = '—';

  @override
  void initState() {
    super.initState();
    _refrescarCache();
  }

  @override
  void dispose() {
    _corpus.cerrar();
    _texto.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ── Registro ────────────────────────────────────────────────────

  void _registrar(String linea) {
    debugPrint('[VITA-TIMING] CORPUS $linea');
    if (!mounted) return;
    setState(() => _log.add(linea));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  static String _kb(int bytes) => '${(bytes / 1024).round()}KB';

  Future<void> _refrescarCache() async {
    final t = await _corpus.tamanoCache();
    if (!mounted) return;
    setState(() => _estadoCache =
        '${t.archivos}/${_corpus.maxArchivos} archivos · '
        '${(t.bytes / 1048576).toStringAsFixed(1)} MB');
  }

  void _describirIndice(IndiceCorpus i) {
    final origen = _corpus.origenIndice?.name ?? '?';
    setState(() => _estadoIndice =
        '$origen · ${i.glosas.length} bases · ${i.totalArchivos} archivos');
  }

  Future<void> _ejecutar(Future<void> Function() tarea) async {
    if (_ocupado) return;
    setState(() => _ocupado = true);
    try {
      await tarea();
    } on CorpusFailure catch (e) {
      _registrar('ERROR ${e.mensaje}');
    } catch (e) {
      _registrar('ERROR $e');
    } finally {
      await _refrescarCache();
      if (mounted) setState(() => _ocupado = false);
    }
  }

  // ── Acciones ────────────────────────────────────────────────────

  Future<void> _revalidar() => _ejecutar(() async {
        final sw = Stopwatch()..start();
        final indice = await _corpus.revalidarIndice();
        _registrar('indice revalidar=${sw.elapsedMilliseconds}ms '
            'origen=${_corpus.origenIndice?.name} '
            'bases=${indice.glosas.length} archivos=${indice.totalArchivos}');
        _describirIndice(indice);
      });

  Future<void> _vaciar() => _ejecutar(() async {
        await _corpus.vaciarCache();
        _registrar('cache vaciada');
      });

  Future<void> _copiarTabla() async {
    final tabla = [
      _Resumen.cabecera,
      for (final r in _resumenes) r.filaMarkdown,
    ].join('\n');
    await Clipboard.setData(ClipboardData(text: tabla));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text('Tabla copiada (${_resumenes.length} filas)')));
  }

  Future<void> _descargar() => _ejecutar(() async {
        final frase = _texto.text.trim();
        _registrar('──────── $frase');
        final total = Stopwatch()..start();
        // Se mide la red al empezar: es la que usa la descarga.
        final red = (widget.tipoRed ?? CorpusDebugScreen.detectarTipoRed)();

        // 1. Tokens
        final tokens = _entrada == _Entrada.glosas
            ? _texto.text.split(',').map((t) => t.trim()).toList()
            : await _tokensDelPln(_texto.text.trim());
        if (tokens.isEmpty) {
          _registrar('sin tokens');
          return;
        }

        // 2. Índice (memoria → disco → red)
        final estabaEnMemoria = _corpus.indice != null;
        final swIndice = Stopwatch()..start();
        final indice = await _corpus.obtenerIndice();
        final msIndice = swIndice.elapsedMilliseconds;
        final origenIndice =
            estabaEnMemoria ? 'memoria' : (_corpus.origenIndice?.name ?? '?');
        _registrar('indice ${msIndice}ms origen=$origenIndice');
        _describirIndice(indice);

        // 3. Plan
        final plan = _corpus.planificar(indice, tokens);
        _registrar('plan ${plan.archivos.length} archivos '
            '${_kb(plan.bytesTotales)} gz'
            '${plan.noEncontradas.isEmpty ? '' : ' faltan=${plan.noEncontradas}'}');
        if (plan.archivos.isEmpty) return;

        // 4. Descarga
        final swDescarga = Stopwatch()..start();
        final r = await _corpus.obtenerArchivos(plan.archivos);
        final msDescarga = swDescarga.elapsedMilliseconds;
        for (final l in r.listos) {
          _registrar('  ${l.deCache ? 'HIT ' : 'MISS'} '
              '${l.archivo.nombre.padRight(20)} '
              '${l.duracion.inMilliseconds}ms ${_kb(l.archivo.bytes)}');
        }
        for (final f in r.fallos.entries) {
          _registrar('  FAIL ${f.key.nombre}: ${f.value.mensaje}');
        }
        final hits = r.listos.where((l) => l.deCache).length;
        final bajados = r.listos
            .where((l) => !l.deCache)
            .fold<int>(0, (t, l) => t + l.archivo.bytes);
        _registrar('descarga ${msDescarga}ms hit=$hits '
            'miss=${r.listos.length - hits} fallos=${r.fallos.length} '
            'red=${_kb(bajados)}');

        // 5. Gunzip, uno a uno para tener el coste de cada archivo. El
        //    texto se descarta: aquí solo interesa cuánto cuesta.
        final swGunzip = Stopwatch()..start();
        var bytesJson = 0;
        for (final l in r.listos) {
          final sw = Stopwatch()..start();
          final json = await CorpusService.descomprimir(l.ruta);
          bytesJson += json.length;
          _registrar('  gunzip ${l.archivo.nombre.padRight(20)} '
              '${sw.elapsedMilliseconds}ms ${_kb(json.length)} json');
        }
        final msGunzip = swGunzip.elapsedMilliseconds;
        _registrar('gunzip ${msGunzip}ms '
            'json=${(bytesJson / 1048576).toStringAsFixed(1)}MB');

        _registrar('TOTAL ${total.elapsedMilliseconds}ms');

        final resumen = _Resumen(
          frase: frase,
          red: await red,
          cache: r.listos.isEmpty
              ? '—'
              : hits == r.listos.length
                  ? 'caliente'
                  : hits == 0
                      ? 'frío'
                      : 'mixto',
          archivos: r.listos.length,
          kb: (plan.bytesTotales / 1024).round(),
          msIndice: msIndice,
          origenIndice: origenIndice,
          msDescarga: msDescarga,
          msGunzip: msGunzip,
          fallos: r.fallos.length,
        );
        setState(() => _resumenes.add(resumen));
        _registrar(resumen.linea);
      });

  /// Misma interpretación de la respuesta del PLN que `_traducir`. Se
  /// duplica aquí para no tocar la pantalla del traductor en esta fase.
  Future<List<String>> _tokensDelPln(String frase) async {
    if (frase.isEmpty) return [];
    final sw = Stopwatch()..start();
    final r = await http
        .post(
          Uri.parse(_urlPln),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'texto': frase}),
        )
        .timeout(const Duration(seconds: 90));
    if (r.statusCode != 200) {
      _registrar('pln HTTP ${r.statusCode}');
      return [];
    }
    final data = jsonDecode(r.body) as Map<String, dynamic>;
    final tokens = <String>[];
    if (data.containsKey('tokens')) {
      for (final tok in data['tokens'] as List) {
        if (tok['t'] == 'glosa') {
          tokens.add(tok['v'] as String);
        } else if (tok['t'] == 'deletreo') {
          for (final letra in (tok['v'] as List).cast<String>()) {
            tokens.add('LETRA:$letra');
          }
        }
      }
    } else {
      tokens.addAll((data['glosas'] as List).cast<String>());
    }
    _registrar('pln ${sw.elapsedMilliseconds}ms tokens=$tokens');
    return tokens;
  }

  // ── UI ──────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Corpus remoto · debug')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SegmentedButton<_Entrada>(
                segments: const [
                  ButtonSegment(value: _Entrada.frase, label: Text('Frase (PLN)')),
                  ButtonSegment(value: _Entrada.glosas, label: Text('Glosas CSV')),
                ],
                selected: {_entrada},
                onSelectionChanged: _ocupado
                    ? null
                    : (s) => setState(() {
                          _entrada = s.first;
                          _texto.text = _ejemplos[_entrada]!;
                        }),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _texto,
                enabled: !_ocupado,
                decoration: InputDecoration(
                  isDense: true,
                  border: const OutlineInputBorder(),
                  hintText: _entrada == _Entrada.frase
                      ? 'Frase en español'
                      : 'BANCO,MAS,LETRA:A',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _ocupado ? null : _descargar,
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Descargar'),
                  ),
                  OutlinedButton(
                    onPressed: _ocupado ? null : _revalidar,
                    child: const Text('Revalidar índice'),
                  ),
                  OutlinedButton(
                    onPressed: _ocupado ? null : _vaciar,
                    child: const Text('Vaciar caché'),
                  ),
                  OutlinedButton.icon(
                    onPressed:
                        _ocupado || _resumenes.isEmpty ? null : _copiarTabla,
                    icon: const Icon(Icons.table_chart_outlined, size: 18),
                    label: Text('Copiar tabla (${_resumenes.length})'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _Dato(etiqueta: 'Índice', valor: _estadoIndice),
              _Dato(etiqueta: 'Caché', valor: _estadoCache),
              const SizedBox(height: 8),
              if (_ocupado) const LinearProgressIndicator(color: VC.primary),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: cs.outline),
                  ),
                  child: _log.isEmpty
                      ? Center(
                          child: Text('Sin mediciones todavía',
                              style: TextStyle(color: cs.onSurfaceVariant)),
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(10),
                          itemCount: _log.length,
                          itemBuilder: (_, i) => SelectableText(
                            _log[i],
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              height: 1.35,
                              color: _log[i].startsWith('ERROR') ||
                                      _log[i].contains('FAIL')
                                  ? cs.error
                                  : cs.onSurface,
                            ),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una medición completa, en el formato de la tabla de resultados.
class _Resumen {
  const _Resumen({
    required this.frase,
    required this.red,
    required this.cache,
    required this.archivos,
    required this.kb,
    required this.msIndice,
    required this.origenIndice,
    required this.msDescarga,
    required this.msGunzip,
    required this.fallos,
  });

  final String frase;
  final String red;
  final String cache;
  final int archivos;
  final int kb;
  final int msIndice;
  final String origenIndice;
  final int msDescarga;
  final int msGunzip;
  final int fallos;

  static const cabecera =
      '| frase | red | caché | archivos | KB gz | índice ms | origen índice '
      '| descarga ms | gunzip ms | fallos |\n'
      '|---|---|---|---:|---:|---:|---|---:|---:|---:|';

  /// Línea final del log: clave=valor, en el mismo orden que la tabla.
  String get linea => 'RESUMEN red=$red cache=$cache archivos=$archivos '
      'kb=$kb indice_ms=$msIndice indice_origen=$origenIndice '
      'descarga_ms=$msDescarga gunzip_ms=$msGunzip fallos=$fallos';

  String get filaMarkdown => '| ${frase.replaceAll('|', '/')} | $red | $cache '
      '| $archivos | $kb | $msIndice | $origenIndice | $msDescarga '
      '| $msGunzip | $fallos |';
}

class _Dato extends StatelessWidget {
  const _Dato({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Text.rich(
        TextSpan(children: [
          TextSpan(
            text: '$etiqueta  ',
            style: TextStyle(
                color: cs.onSurfaceVariant,
                fontSize: 12,
                fontWeight: FontWeight.w600),
          ),
          TextSpan(
              text: valor, style: TextStyle(color: cs.onSurface, fontSize: 12)),
        ]),
      ),
    );
  }
}
