import 'package:flutter/material.dart';
import '../vita_theme.dart';
import '../vita_settings.dart';

class HistorialScreen extends StatelessWidget {
  final AppSettings settings;
  const HistorialScreen({super.key, required this.settings});

  String _fmtTimestamp(DateTime ts) {
    final diff = DateTime.now().difference(ts);
    if (diff.inSeconds < 60) return 'Ahora';
    if (diff.inMinutes < 60) return 'Hace ${diff.inMinutes} min';
    if (diff.inHours < 24) return 'Hace ${diff.inHours} h';
    return '${ts.day}/${ts.month}/${ts.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          ListenableBuilder(
            listenable: settings,
            builder: (ctx, _) {
              if (settings.historial.isEmpty) return const SizedBox();
              return IconButton(
                icon: Icon(Icons.delete_sweep_outlined,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant),
                tooltip: 'Limpiar historial',
                onPressed: () => _confirmClear(ctx),
              );
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          if (settings.historial.isEmpty) return const _EmptyState();
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            itemCount: settings.historial.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, i) {
              final entry = settings.historial[i];
              return _HistorialTile(
                entry: entry,
                timestamp: _fmtTimestamp(entry.timestamp),
                onTap: () => Navigator.pop(context, entry.texto),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context) async {
    final cs = Theme.of(context).colorScheme;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: VitaColors.of(context).cardSurface,
        title: Text('Limpiar historial',
            style: TextStyle(
                color: cs.onSurface,
                fontSize: 16,
                fontWeight: FontWeight.w600)),
        content: Text('¿Eliminar todas las traducciones guardadas?',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancelar',
                style: TextStyle(color: cs.onSurfaceVariant)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Limpiar',
                style: TextStyle(color: cs.error)),
          ),
        ],
      ),
    );
    if (confirm == true) settings.clearHistorial();
  }
}

// ── Tile ──────────────────────────────────────────────────────────

class _HistorialTile extends StatelessWidget {
  final HistorialEntry entry;
  final String timestamp;
  final VoidCallback onTap;

  const _HistorialTile({
    required this.entry,
    required this.timestamp,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: VitaColors.of(context).cardSurface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: cs.outline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    entry.texto,
                    style: TextStyle(
                      color: cs.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  timestamp,
                  style: TextStyle(
                      color: cs.onSurfaceVariant, fontSize: 11),
                ),
              ],
            ),
            if (entry.glosas.isNotEmpty) ...[
              const SizedBox(height: 7),
              Wrap(
                spacing: 5,
                runSpacing: 4,
                children: entry.glosas.take(10).map(_GlosaChip.new).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GlosaChip extends StatelessWidget {
  final String glosa;
  const _GlosaChip(this.glosa);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: VC.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: VC.primary.withValues(alpha: 0.25)),
      ),
      child: Text(
        glosa,
        style: const TextStyle(
          color: VC.primary,
          fontSize: 11,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

// ── Empty state ───────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.history_rounded,
            size: 72,
            color: cs.onSurfaceVariant.withValues(alpha: 0.22),
          ),
          const SizedBox(height: 18),
          Text(
            'Sin traducciones todavía',
            style: TextStyle(
              color: cs.onSurfaceVariant,
              fontSize: 15,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Tus frases traducidas aparecerán aquí',
            style: TextStyle(
              color: cs.onSurfaceVariant.withValues(alpha: 0.5),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
