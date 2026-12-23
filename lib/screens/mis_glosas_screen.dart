import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/prototipo_config.dart';
import '../models/glosa_usuario.dart';
import '../services/auth_service.dart';
import '../services/glosas_service.dart';
import '../vita_theme.dart';
import 'auth/auth_gate.dart';
import 'consejos_grabacion_screen.dart';

/// Listado y CRUD de las glosas personales del usuario.
class MisGlosasScreen extends StatefulWidget {
  const MisGlosasScreen({
    super.key,
    this.service,
    this.authService,
    this.modoDesarrollador,
    this.intervaloRefresco = const Duration(seconds: 10),
  });

  final GlosasService? service;

  /// Solo para pruebas: permite inyectar el guard sin Supabase inicializado.
  final AuthService? authService;

  /// Muestra "Subir archivo JSON". Por defecto: debug o VITA_DESARROLLADOR.
  final bool? modoDesarrollador;

  /// Cada cuánto se refresca la lista mientras haya videos en proceso.
  final Duration intervaloRefresco;

  @override
  State<MisGlosasScreen> createState() => _MisGlosasScreenState();
}

class _MisGlosasScreenState extends State<MisGlosasScreen> {
  late final GlosasService _svc = widget.service ?? GlosasService();
  late final bool _desarrollador =
      widget.modoDesarrollador ?? (kDebugMode || PrototipoConfig.desarrollador);

  List<GlosaUsuario>? _glosas;
  String? _error;
  bool _subiendo = false;
  Timer? _refresco;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _refresco?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final lista = await _svc.listarGlosas();
      if (!mounted) return;
      setState(() {
        _glosas = lista;
        _error = null;
      });
    } on GlosaFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _glosas ??= const [];
        _error = e.mensaje;
      });
    }
    _programarRefresco();
  }

  /// Refresca solo mientras haya algún video pendiente o en proceso.
  void _programarRefresco() {
    final hayEnProceso = _glosas?.any((g) => g.enProceso) ?? false;
    if (!mounted || !hayEnProceso) {
      _refresco?.cancel();
      _refresco = null;
      return;
    }
    _refresco ??= Timer.periodic(widget.intervaloRefresco, (_) => _cargar());
  }

  void _avisar(String mensaje, {bool esError = false}) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(mensaje),
        backgroundColor: esError ? cs.error : VC.primary,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  // ── Alta ─────────────────────────────────────────────────────────

  Future<void> _agregar() async {
    final FilePickerResult? sel;
    try {
      sel = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: false,
      );
    } catch (_) {
      _avisar('No se pudo abrir el selector de archivos.', esError: true);
      return;
    }

    final archivo = sel?.files.single;
    final ruta = archivo?.path;
    if (archivo == null || ruta == null) return;

    if (!mounted) return;
    final nombre = await _pedirNombre(
      titulo: 'Nombre de la glosa',
      inicial: GlosaUsuario.sugerirNombre(archivo.name),
      accion: 'Subir',
    );
    if (nombre == null || !mounted) return;

    setState(() => _subiendo = true);
    try {
      await _svc.crearGlosa(nombre: nombre, rutaJsonLocal: ruta);
      if (!mounted) return;
      _avisar('Glosa "$nombre" creada.');
      await _cargar();
    } on GlosaFailure catch (e) {
      _avisar(e.mensaje, esError: true);
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  /// Consejos → grabación → nombre → sube el video a la cola del procesador.
  Future<void> _grabar({String nombreInicial = ''}) async {
    final ruta = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const ConsejosGrabacionScreen()),
    );
    if (ruta == null || !mounted) return;

    final nombre = await _pedirNombre(
      titulo: 'Nombre de la seña',
      inicial: nombreInicial,
      accion: 'Subir',
    );
    if (nombre == null || !mounted) {
      _borrarLocal(ruta);
      return;
    }

    setState(() => _subiendo = true);
    try {
      await _svc.subirVideo(nombre: nombre, rutaVideoLocal: ruta);
      _borrarLocal(ruta);
      if (!mounted) return;
      _avisar('Tu seña "$nombre" se está procesando.');
      await _cargar();
    } on GlosaFailure catch (e) {
      _avisar(e.mensaje, esError: true);
    } finally {
      if (mounted) setState(() => _subiendo = false);
    }
  }

  static void _borrarLocal(String ruta) {
    try {
      File(ruta).deleteSync();
    } catch (_) {}
  }

  /// "Agregar": en modo desarrollador ofrece también subir un JSON; si no, graba.
  void _agregarPulsado() => _desarrollador ? _opcionesAgregar() : _grabar();

  // ── Glosas que no se pudieron usar ───────────────────────────────

  /// Borra la glosa fallida (libera el nombre) y vuelve a grabar con él.
  Future<void> _grabarDeNuevo(GlosaUsuario g) async {
    if (!await _descartar(g, avisar: false)) return;
    if (mounted) await _grabar(nombreInicial: g.nombre);
  }

  Future<bool> _descartar(GlosaUsuario g, {bool avisar = true}) async {
    try {
      await _svc.borrarFallida(g);
      if (avisar) _avisar('Glosa descartada.');
      await _cargar();
      return true;
    } on GlosaFailure catch (e) {
      _avisar(e.mensaje, esError: true);
      return false;
    }
  }

  void _detalleFallida(GlosaUsuario g) {
    final cs = Theme.of(context).colorScheme;
    final mensajes = g.mensajes.where((m) => m.texto.isNotEmpty).toList();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: VitaColors.of(context).cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(g.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4)),
                  ),
                  _EstadoChip(glosa: g),
                ],
              ),
              const SizedBox(height: 12),
              Text(g.tituloProcesado ?? 'No pudimos usar este video.',
                  style: TextStyle(
                      color: cs.onSurface, fontSize: 15, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              if (mensajes.isEmpty)
                Text('Graba la seña de nuevo siguiendo los consejos.',
                    style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14, height: 1.4))
              else
                for (final m in mensajes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          switch (m.nivel) {
                            'error' => Icons.error_outline_rounded,
                            'aviso' => Icons.warning_amber_rounded,
                            _ => Icons.info_outline_rounded,
                          },
                          size: 18,
                          color: m.nivel == 'error' ? cs.error : cs.onSurfaceVariant,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(m.texto,
                              style: TextStyle(
                                  color: cs.onSurfaceVariant, fontSize: 14, height: 1.4)),
                        ),
                      ],
                    ),
                  ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _descartar(g);
                    },
                    style: TextButton.styleFrom(foregroundColor: cs.error),
                    child: const Text('Descartar'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: VC.primary),
                    icon: const Icon(Icons.videocam_rounded, size: 18),
                    label: const Text('Grabar de nuevo'),
                    onPressed: () {
                      Navigator.pop(ctx);
                      _grabarDeNuevo(g);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Toque en una glosa: detalle si falló; si no, su menú.
  void _tocar(GlosaUsuario g) => g.fallida ? _detalleFallida(g) : _menu(g);

  /// "Grabar seña" o "Subir archivo JSON".
  void _opcionesAgregar() {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VitaColors.of(context).cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.videocam_rounded, color: VC.primary, size: 22),
              title: Text('Grabar seña', style: TextStyle(color: cs.onSurface, fontSize: 15)),
              onTap: () {
                Navigator.pop(ctx);
                _grabar();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_rounded, color: VC.primary, size: 22),
              title: Text('Subir archivo JSON',
                  style: TextStyle(color: cs.onSurface, fontSize: 15)),
              onTap: () {
                Navigator.pop(ctx);
                _agregar();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ── Renombrar / eliminar ─────────────────────────────────────────

  Future<void> _renombrar(GlosaUsuario g) async {
    final nombre = await _pedirNombre(
      titulo: 'Renombrar glosa',
      inicial: g.nombre,
      accion: 'Guardar',
    );
    if (nombre == null || nombre == g.nombre || !mounted) return;

    try {
      await _svc.renombrarGlosa(g.id, nombre);
      if (!mounted) return;
      _avisar('Renombrada a "$nombre".');
      await _cargar();
    } on GlosaFailure catch (e) {
      _avisar(e.mensaje, esError: true);
    }
  }

  Future<void> _eliminar(GlosaUsuario g) async {
    final cs = Theme.of(context).colorScheme;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VitaColors.of(ctx).cardSurface,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text('Eliminar glosa',
            style: TextStyle(
                color: cs.onSurface,
                fontSize: 17,
                fontWeight: FontWeight.w600)),
        content: Text(
          '¿Eliminar "${g.nombre}"? Dejará de aparecer en tu lista.',
          style: TextStyle(
              color: cs.onSurfaceVariant, fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: cs.error),
            child: const Text('Eliminar',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    try {
      await _svc.eliminarGlosa(g.id);
      if (!mounted) return;
      _avisar('Glosa eliminada.');
      await _cargar();
    } on GlosaFailure catch (e) {
      _avisar(e.mensaje, esError: true);
    }
  }

  /// Pide un nombre de glosa. El controller lo administra [_DialogoNombre],
  /// que lo destruye en su propio dispose(): destruirlo al completarse el
  /// future lo dejaba muerto mientras el diálogo aún se animaba al cerrarse.
  Future<String?> _pedirNombre({
    required String titulo,
    required String inicial,
    required String accion,
  }) {
    return showDialog<String>(
      context: context,
      builder: (ctx) => _DialogoNombre(
        titulo: titulo,
        inicial: inicial,
        accion: accion,
      ),
    );
  }

  void _menu(GlosaUsuario g) {
    final cs = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: VitaColors.of(context).cardSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(
                color: cs.outline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      g.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // Mientras el worker procesa el video solo se puede eliminar.
            if (!g.enProceso)
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded,
                    color: VC.primary, size: 21),
                title: Text('Renombrar',
                    style: TextStyle(color: cs.onSurface, fontSize: 15)),
                onTap: () {
                  Navigator.pop(ctx);
                  _renombrar(g);
                },
              ),
            ListTile(
              leading:
                  Icon(Icons.delete_outline_rounded, color: cs.error, size: 21),
              title: Text('Eliminar',
                  style: TextStyle(color: cs.error, fontSize: 15)),
              onTap: () {
                Navigator.pop(ctx);
                _eliminar(g);
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ── UI ───────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AuthGuard(
      authService: widget.authService,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Mis Glosas'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _subiendo ? null : _agregarPulsado,
          backgroundColor: _subiendo ? cs.outline : VC.primary,
          foregroundColor: Colors.white,
          icon: _subiendo
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    valueColor: AlwaysStoppedAnimation(Colors.white),
                  ),
                )
              : Icon(_desarrollador ? Icons.add_rounded : Icons.videocam_rounded),
          label: Text(_subiendo
              ? 'Subiendo…'
              : (_desarrollador ? 'Agregar' : 'Grabar seña')),
        ),
        body: RefreshIndicator(
          color: VC.primary,
          onRefresh: _cargar,
          child: _cuerpo(),
        ),
      ),
    );
  }

  Widget _cuerpo() {
    final glosas = _glosas;

    if (glosas == null) {
      return const Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.4,
          valueColor: AlwaysStoppedAnimation(VC.primary),
        ),
      );
    }

    if (glosas.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(28, 80, 28, 40),
        children: [
          _EmptyState(error: _error, onReintentar: _cargar),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 96),
      itemCount: glosas.length + (_error == null ? 0 : 1),
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        if (_error != null && i == 0) {
          return _ErrorBanner(mensaje: _error!);
        }
        final g = glosas[i - (_error == null ? 0 : 1)];
        return _GlosaTile(glosa: g, onTap: () => _tocar(g));
      },
    );
  }
}

// ── Piezas de UI ───────────────────────────────────────────────────

class _DialogoNombre extends StatefulWidget {
  const _DialogoNombre({
    required this.titulo,
    required this.inicial,
    required this.accion,
  });

  final String titulo;
  final String inicial;
  final String accion;

  @override
  State<_DialogoNombre> createState() => _DialogoNombreState();
}

class _DialogoNombreState extends State<_DialogoNombre> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.inicial);
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _aceptar() {
    if (_formKey.currentState?.validate() ?? false) {
      Navigator.pop(context, _ctrl.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      backgroundColor: VitaColors.of(context).cardSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(widget.titulo,
          style: TextStyle(
              color: cs.onSurface, fontSize: 17, fontWeight: FontWeight.w600)),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          style: TextStyle(color: cs.onSurface, fontSize: 15),
          decoration: const InputDecoration(
            hintText: 'MI_GLOSA_1',
            errorStyle: TextStyle(fontSize: 12),
          ),
          validator: GlosaUsuario.validarNombre,
          onFieldSubmitted: (_) => _aceptar(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          style: TextButton.styleFrom(foregroundColor: cs.onSurfaceVariant),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: _aceptar,
          style: TextButton.styleFrom(foregroundColor: VC.primary),
          child: Text(widget.accion,
              style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}


class _GlosaTile extends StatelessWidget {
  const _GlosaTile({required this.glosa, required this.onTap});

  final GlosaUsuario glosa;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: VitaColors.of(context).cardSurface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outline),
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: VC.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: const Icon(Icons.sign_language_rounded,
                    color: VC.primary, size: 20),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      glosa.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _subtitulo(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                    ),
                  ],
                ),
              ),
              _EstadoChip(glosa: glosa),
              const SizedBox(width: 4),
              Icon(Icons.more_vert_rounded,
                  color: cs.onSurfaceVariant, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  String _subtitulo() {
    if (glosa.enProceso) return 'Procesando tu video…';
    if (glosa.fallida) return glosa.tituloProcesado ?? 'No pudimos usar este video';
    final partes = <String>[];
    if (glosa.nFrames != null) partes.add('${glosa.nFrames} frames');
    final f = glosa.creadoEn;
    if (f != null) {
      final l = f.toLocal();
      partes.add('${l.day.toString().padLeft(2, '0')}/'
          '${l.month.toString().padLeft(2, '0')}/${l.year}');
    }
    return partes.isEmpty ? 'Glosa personal' : partes.join('  ·  ');
  }
}

/// Estado del procesador; en las glosas listas, su calidad.
class _EstadoChip extends StatelessWidget {
  const _EstadoChip({required this.glosa});

  final GlosaUsuario glosa;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (String? texto, Color color, bool girando) = switch (glosa.estado) {
      GlosaUsuario.estadoPendiente => ('EN COLA', cs.onSurfaceVariant, false),
      GlosaUsuario.estadoProcesando => ('PROCESANDO', VC.secondary, true),
      GlosaUsuario.estadoRechazado => ('RECHAZADA', cs.error, false),
      GlosaUsuario.estadoError => ('ERROR', cs.error, false),
      _ => switch (glosa.calidad?.toUpperCase()) {
          'ALTA' => ('ALTA', VC.primary, false),
          'MEDIA' => ('MEDIA', const Color(0xFF8A6614), false),
          'BAJA' => ('BAJA', cs.error, false),
          null => (null, cs.onSurfaceVariant, false),
          final otra => (otra, cs.onSurfaceVariant, false),
        },
    };
    if (texto == null) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (girando) ...[
            SizedBox(
              width: 9,
              height: 9,
              child: CircularProgressIndicator(
                  strokeWidth: 1.6, valueColor: AlwaysStoppedAnimation(color)),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            texto,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.mensaje});

  final String mensaje;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cs.error.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.error.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: cs.error),
          const SizedBox(width: 10),
          Expanded(
            child: Text(mensaje,
                style: TextStyle(color: cs.error, fontSize: 13, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.error, required this.onReintentar});

  final String? error;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (error != null) {
      return Column(
        children: [
          Icon(Icons.cloud_off_rounded, size: 44, color: cs.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(
            error!,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: cs.onSurfaceVariant, fontSize: 14, height: 1.45),
          ),
          const SizedBox(height: 20),
          Center(
            child: TextButton.icon(
              onPressed: onReintentar,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              style: TextButton.styleFrom(foregroundColor: VC.primary),
              label: const Text('Reintentar'),
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: VC.primary.withValues(alpha: 0.10),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.sign_language_rounded,
              color: VC.primary, size: 36),
        ),
        const SizedBox(height: 22),
        Text(
          'Todavía no tienes glosas',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: cs.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Toca "Grabar seña" para grabar una seña con la cámara. El nombre '
          'debe ir en mayúsculas, como MI_SENA_1.',
          textAlign: TextAlign.center,
          style: TextStyle(
              color: cs.onSurfaceVariant, fontSize: 13.5, height: 1.5),
        ),
      ],
    );
  }
}
