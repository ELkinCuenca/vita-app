import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../config/prototipo_config.dart';
import '../services/auth_service.dart';
import '../vita_theme.dart';
import '../vita_settings.dart';
import 'acerca_screen.dart';
import 'debug/corpus_debug_screen.dart';
import 'mis_glosas_screen.dart';

class AjustesScreen extends StatelessWidget {
  final AppSettings settings;
  const AjustesScreen({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ajustes'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          final cs = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 40),
            children: [
              // ── Apariencia ─────────────────────────────────────────
              const _SectionHeader('Apariencia'),
              _Card(
                children: [
                  _SettingRow(
                    icon: Icons.palette_outlined,
                    title: 'Tema de la aplicación',
                    subtitle: _themeModeLabel(settings.themeMode),
                  ),
                  const SizedBox(height: 10),
                  _ThemeModeSelector(settings: settings),
                ],
              ),
              const SizedBox(height: 28),

              // ── Reconocimiento de voz ─────────────────────────────
              const _SectionHeader('Reconocimiento de Voz'),
              _Card(
                children: [
                  _SettingRow(
                    icon: Icons.language_rounded,
                    title: 'Idioma / Variante',
                    subtitle: 'Locale usado por el STT',
                    trailing: DropdownButton<String>(
                      value: settings.localeId,
                      dropdownColor: VitaColors.of(context).cardSurface,
                      style: TextStyle(color: cs.onSurface, fontSize: 14),
                      icon: Icon(Icons.expand_more, color: cs.onSurfaceVariant),
                      underline: const SizedBox(),
                      items: _localeItems(settings),
                      onChanged: (v) {
                        if (v != null) settings.setLocale(v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // ── Avatar ────────────────────────────────────────────
              const _SectionHeader('Avatar'),
              _Card(
                children: [
                  _SettingRow(
                    icon: Icons.speed_rounded,
                    title: 'Botón de velocidad',
                    subtitle:
                        '${settings.esquinaVelocidad.etiqueta} de la vista del avatar',
                  ),
                  const SizedBox(height: 10),
                  _EsquinaSelector(settings: settings),
                ],
              ),
              const SizedBox(height: 28),

              // ── Accesibilidad ─────────────────────────────────────
              const _SectionHeader('Accesibilidad'),
              _Card(
                children: [
                  _SettingRow(
                    icon: Icons.text_fields_rounded,
                    title: 'Tamaño de texto',
                    subtitle: _textScaleLabel(settings.textScale),
                  ),
                  Slider(
                    value: settings.textScale,
                    min: 0.8,
                    max: 1.5,
                    divisions: 7,
                    label: _textScaleLabel(settings.textScale),
                    onChanged: settings.setTextScale,
                  ),
                  _SliderLabels(
                      labels: const ['Pequeño', 'Normal', 'Grande']),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: cs.outline),
                    ),
                    child: Text(
                      'YO  ·  QUERER  ·  BANCO',
                      style: TextStyle(
                        fontSize: 15 * settings.textScale,
                        color: cs.onSurface,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),

              // ── Mi cuenta ─────────────────────────────────────────
              // Solo tiene sentido con sesión: sin ella el AuthGuard ya
              // habría devuelto al login antes de llegar aquí. En el APK
              // prototipo (VITA_SIN_LOGIN) Supabase no está inicializado.
              if (!PrototipoConfig.sinLogin && AuthService().isLoggedIn) ...[
                const _SectionHeader('Mi cuenta'),
                _Card(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.push(
                        context,
                        PageRouteBuilder(
                          pageBuilder: (ctx, anim, _) => const MisGlosasScreen(),
                          transitionsBuilder: (ctx, anim, _, child) =>
                              FadeTransition(
                            opacity: CurvedAnimation(
                                parent: anim, curve: Curves.easeIn),
                            child: child,
                          ),
                          transitionDuration: const Duration(milliseconds: 220),
                        ),
                      ),
                      child: _SettingRow(
                        icon: Icons.folder_special_outlined,
                        title: 'Mis Glosas',
                        subtitle: 'Glosas personales que has subido',
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: cs.onSurfaceVariant,
                          size: 18,
                        ),
                      ),
                    ),
                    Divider(height: 20, color: cs.outline),
                    _SettingRow(
                      icon: Icons.back_hand_outlined,
                      title: 'Usar mis señas',
                      subtitle: 'El avatar usa tus glosas listas en lugar de las oficiales',
                      trailing: Switch(
                        value: settings.usarMisSenas,
                        onChanged: settings.setUsarMisSenas,
                      ),
                    ),
                    Divider(height: 20, color: cs.outline),
                    const _CerrarSesionRow(),
                  ],
                ),
                const SizedBox(height: 28),
              ],

              // ── Información ───────────────────────────────────────────
              const _SectionHeader('Información'),
              _Card(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => Navigator.push(
                      context,
                      PageRouteBuilder(
                        pageBuilder: (ctx, anim, _) => const AcercaScreen(),
                        transitionsBuilder: (ctx, anim, _, child) =>
                            FadeTransition(
                          opacity: CurvedAnimation(
                              parent: anim, curve: Curves.easeIn),
                          child: child,
                        ),
                        transitionDuration: const Duration(milliseconds: 220),
                      ),
                    ),
                    child: _SettingRow(
                      icon: Icons.info_outline_rounded,
                      title: 'Acerca de V.I.T.A.',
                      subtitle: 'Versión 1.0.1 · Univ. Técnica de Machala',
                      trailing: Icon(
                        Icons.chevron_right_rounded,
                        color: cs.onSurfaceVariant,
                        size: 18,
                      ),
                    ),
                  ),
                ],
              ),

              // ── Depuración ────────────────────────────────────────────
              // kDebugMode es constante: en release este bloque no se
              // compila.
              if (kDebugMode) ...[
                const SizedBox(height: 28),
                const _SectionHeader('Depuración'),
                _Card(
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const CorpusDebugScreen()),
                      ),
                      child: _SettingRow(
                        icon: Icons.cloud_download_outlined,
                        title: 'Corpus remoto',
                        subtitle: 'Mide índice, descarga, caché y gunzip',
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: cs.onSurfaceVariant,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  static String _textScaleLabel(double v) {
    if (v <= 0.89) return 'Pequeño';
    if (v <= 1.09) return 'Normal';
    if (v <= 1.29) return 'Grande';
    return 'Muy grande';
  }

  static String _themeModeLabel(ThemeMode m) => switch (m) {
        ThemeMode.system => 'Sigue al sistema',
        ThemeMode.light  => 'Claro',
        ThemeMode.dark   => 'Oscuro',
      };

  static List<DropdownMenuItem<String>> _localeItems(AppSettings s) {
    final priority = ['es_EC', 'es_419', 'es_ES', 'es_US', 'es_MX'];
    final items = [
      ...priority.where(s.availableLocales.contains),
      ...s.availableLocales.where((l) => !priority.contains(l)).take(4),
    ];
    if (items.isEmpty) items.add(s.localeId);
    return items
        .map((id) => DropdownMenuItem(
              value: id,
              child: Text(_localeLabel(id)),
            ))
        .toList();
  }

  static String _localeLabel(String id) {
    const map = {
      'es_EC': 'Español — Ecuador',
      'es_419': 'Español — Latinoamérica',
      'es_ES': 'Español — España',
      'es_US': 'Español — EE.UU.',
      'es_MX': 'Español — México',
      'es_CO': 'Español — Colombia',
      'es_AR': 'Español — Argentina',
    };
    return map[id] ?? id;
  }
}

// ── Sesión ────────────────────────────────────────────────────────

class _CerrarSesionRow extends StatefulWidget {
  const _CerrarSesionRow();

  @override
  State<_CerrarSesionRow> createState() => _CerrarSesionRowState();
}

class _CerrarSesionRowState extends State<_CerrarSesionRow> {
  final _auth = AuthService();
  bool _cerrando = false;

  Future<void> _confirmarYCerrar() async {
    final cs = Theme.of(context).colorScheme;

    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VitaColors.of(ctx).cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        title: Text(
          'Cerrar sesión',
          style: TextStyle(
            color: cs.onSurface,
            fontSize: 17,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          '¿Seguro que quieres cerrar sesión? Tendrás que volver a '
          'iniciarla para usar el traductor.',
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 14,
            height: 1.4,
          ),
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
            child: const Text(
              'Cerrar sesión',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmado != true || !mounted) return;

    setState(() => _cerrando = true);
    try {
      await _auth.signOut();
      // No se navega aquí: VitaApp escucha el cambio de sesión y reinicia la
      // pila hacia el login.
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() => _cerrando = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.mensaje)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final email = _auth.currentUser?.email;

    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: _cerrando ? null : _confirmarYCerrar,
      child: Row(
        children: [
          Icon(Icons.logout_rounded, size: 20, color: cs.error),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cerrar sesión',
                  style: TextStyle(
                    color: cs.error,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  email ?? 'Sesión activa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12),
                ),
              ],
            ),
          ),
          if (_cerrando)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(cs.error),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Helpers de UI ─────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: VC.primary,
          letterSpacing: 1.8,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  final List<Widget> children;
  const _Card({required this.children});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      decoration: BoxDecoration(
        color: VitaColors.of(context).cardSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _SettingRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Icon(icon, size: 20, color: VC.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: TextStyle(
                      color: cs.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w500)),
              Text(subtitle,
                  style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _SliderLabels extends StatelessWidget {
  final List<String> labels;
  const _SliderLabels({required this.labels});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: labels
            .map((l) =>
                Text(l, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 11)))
            .toList(),
      ),
    );
  }
}

class _ThemeModeSelector extends StatelessWidget {
  final AppSettings settings;
  const _ThemeModeSelector({required this.settings});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _ThemeOption(
          icon: Icons.brightness_auto_rounded,
          label: 'Sistema',
          selected: settings.themeMode == ThemeMode.system,
          onTap: () => settings.setThemeMode(ThemeMode.system),
        ),
        const SizedBox(width: 4),
        _ThemeOption(
          icon: Icons.light_mode_rounded,
          label: 'Claro',
          selected: settings.themeMode == ThemeMode.light,
          onTap: () => settings.setThemeMode(ThemeMode.light),
        ),
        const SizedBox(width: 4),
        _ThemeOption(
          icon: Icons.dark_mode_rounded,
          label: 'Oscuro',
          selected: settings.themeMode == ThemeMode.dark,
          onTap: () => settings.setThemeMode(ThemeMode.dark),
        ),
      ],
    );
  }
}

/// Esquina fija del botón de velocidad sobre la vista del avatar (2×2).
class _EsquinaSelector extends StatelessWidget {
  final AppSettings settings;
  const _EsquinaSelector({required this.settings});

  Widget _opcion(EsquinaVelocidad e, IconData icono, String etiqueta) =>
      _ThemeOption(
        icon: icono,
        label: etiqueta,
        selected: settings.esquinaVelocidad == e,
        onTap: () => settings.setEsquinaVelocidad(e),
      );

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(children: [
          _opcion(EsquinaVelocidad.superiorIzquierda,
              Icons.north_west_rounded, 'Arriba izq.'),
          const SizedBox(width: 4),
          _opcion(EsquinaVelocidad.superiorDerecha,
              Icons.north_east_rounded, 'Arriba der.'),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          _opcion(EsquinaVelocidad.inferiorIzquierda,
              Icons.south_west_rounded, 'Abajo izq.'),
          const SizedBox(width: 4),
          _opcion(EsquinaVelocidad.inferiorDerecha,
              Icons.south_east_rounded, 'Abajo der.'),
        ]),
      ],
    );
  }
}

class _ThemeOption extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeOption({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? cs.primary.withValues(alpha: 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? cs.primary : cs.outline,
              width: selected ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  size: 18,
                  color: selected ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                  fontWeight:
                      selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
