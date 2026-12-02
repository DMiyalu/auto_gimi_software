import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:vibration/vibration.dart';

import '../../../../core/routing/routes.dart';
import '../providers/pending_envoi_alert_providers.dart';

const _alertRed = Color(0xFFD92D20);

/// Enveloppe les routes authentifiées : affiche en haut de l'écran une bande
/// d'alerte quand des envois attendent la validation du gérant depuis trop
/// longtemps, et émet son + vibration (au franchissement du seuil puis
/// chaque minute) tant que l'application est au premier plan.
class PendingEnvoiAlertHost extends ConsumerStatefulWidget {
  const PendingEnvoiAlertHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<PendingEnvoiAlertHost> createState() =>
      _PendingEnvoiAlertHostState();
}

class _PendingEnvoiAlertHostState extends ConsumerState<PendingEnvoiAlertHost> {
  final _scheduler = EnvoiAlertScheduler();
  AudioPlayer? _player;

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  void _onOverdueChanged(List<OverdueEnvoi> overdue) {
    final now = ref.read(envoiNowProvider);
    final shouldAlert = _scheduler.shouldAlert(
      overdue.map((o) => o.envoi.id),
      now,
    );
    if (!shouldAlert) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    unawaited(_ringAndVibrate());
  }

  Future<void> _ringAndVibrate() async {
    // Best-effort : un souci audio/vibreur ne doit jamais casser l'écran.
    try {
      final player = _player ??= AudioPlayer()
        ..audioCache = AudioCache(prefix: 'public/');
      await player.stop();
      await player.play(AssetSource('audio/order_alert.wav'));
    } catch (_) {}
    try {
      if (await Vibration.hasVibrator()) {
        await Vibration.vibrate(pattern: [0, 350, 150, 350, 150, 350]);
      } else {
        await HapticFeedback.heavyImpact();
      }
    } catch (_) {
      await HapticFeedback.heavyImpact();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<List<OverdueEnvoi>>(
      overdueEnvoisProvider,
      (_, next) => _onOverdueChanged(next),
    );
    final overdue = ref.watch(overdueEnvoisProvider);
    final visible = overdue.isNotEmpty;

    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: visible
              ? _AlertBanner(overdue: overdue)
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          // Le bandeau consomme déjà la zone d'encoche : l'écran en dessous
          // ne doit pas la réserver une seconde fois.
          child: visible
              ? MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: widget.child,
                )
              : widget.child,
        ),
      ],
    );
  }
}

class _AlertBanner extends ConsumerWidget {
  const _AlertBanner({required this.overdue});

  final List<OverdueEnvoi> overdue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final threshold = ref.watch(envoiAlertThresholdProvider);
    final oldest = overdue.first;
    final count = overdue.length;
    final title = count == 1
        ? '1 envoi attend validation depuis plus de $threshold min'
        : '$count envois attendent validation depuis plus de $threshold min';
    final detail =
        '${oldest.commandeLabel} · envoi n°${oldest.envoi.number} · '
        '${formatEnvoiWaiting(oldest.waiting)}';

    return Material(
      key: const Key('pending_envoi_alert_banner'),
      color: _alertRed,
      child: InkWell(
        onTap: () => _open(context),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
            child: Row(
              children: [
                const _PulsingIcon(),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.9),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context) {
    final commandeIds = overdue.map((o) => o.envoi.commandeId).toSet();
    if (commandeIds.length == 1) {
      context.push(Routes.commandeEnvoisPath(commandeIds.first));
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Envois à valider en retard',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            for (final o in overdue)
              ListTile(
                leading: const Icon(Icons.timer_outlined, color: _alertRed),
                title: Text('${o.commandeLabel} · envoi n°${o.envoi.number}'),
                subtitle: Text(
                  '${o.envoi.totalQuantity} article(s) · '
                  'en attente depuis ${formatEnvoiWaiting(o.waiting)}',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  context.push(Routes.commandeEnvoisPath(o.envoi.commandeId));
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _PulsingIcon extends StatefulWidget {
  const _PulsingIcon();

  @override
  State<_PulsingIcon> createState() => _PulsingIconState();
}

class _PulsingIconState extends State<_PulsingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween(begin: 0.45, end: 1.0).animate(_controller),
      child: const Icon(
        Icons.notifications_active_rounded,
        color: Colors.white,
        size: 26,
      ),
    );
  }
}

/// Puce « En attente · 3 min » : orange avant le seuil, rouge au-delà.
class EnvoiWaitingChip extends ConsumerWidget {
  const EnvoiWaitingChip({
    super.key,
    required this.since,
    this.prefix = 'En attente',
    this.compact = false,
  });

  final DateTime since;
  final String prefix;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(envoiNowProvider);
    final threshold = ref.watch(envoiAlertThresholdProvider);
    final waiting = now.difference(since);
    final overdue = waiting >= Duration(minutes: threshold);
    final color = overdue ? _alertRed : const Color(0xFFFF8A00);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            overdue ? Icons.warning_amber_rounded : Icons.timer_outlined,
            color: Colors.white,
            size: compact ? 12 : 14,
          ),
          const SizedBox(width: 4),
          Text(
            '$prefix · ${formatEnvoiWaiting(waiting)}',
            style: TextStyle(
              color: Colors.white,
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
