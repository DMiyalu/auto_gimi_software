import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/presentation/screens/splash_screen.dart';
import '../../../../core/sync/auto_sync_coordinator.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../restaurant/presentation/widgets/pending_envoi_alert_banner.dart';

/// Point d'ancrage des routes authentifiées : ne dessine plus aucun chrome
/// (Scaffold/bottom nav) lui-même — chaque écran racine choisit son propre
/// habillage via [PrimaryScaffold], et les écrans secondaires gardent leur
/// simple [AppBar]. Son seul rôle restant est de garder le coordinateur de
/// synchro automatique vivant tant que l'utilisateur est sur une route
/// authentifiée, peu importe l'écran affiché. Il porte aussi la bande
/// d'alerte des envois en attente de validation ([PendingEnvoiAlertHost]).
class AppShellScreen extends ConsumerWidget {
  const AppShellScreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(autoSyncCoordinatorProvider);
    final establishmentId = ref.watch(currentEstablishmentIdProvider);
    final establishment = ref.watch(currentEstablishmentProvider);
    if (establishmentId != null &&
        establishmentId.isNotEmpty &&
        !establishment.hasValue) {
      return const SplashScreen();
    }
    return PendingEnvoiAlertHost(child: child);
  }
}
