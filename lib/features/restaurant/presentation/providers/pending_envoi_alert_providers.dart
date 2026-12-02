import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../../settings/presentation/providers/locale_provider.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import 'commande_providers.dart';

const _thresholdKey = 'envoi_validation_alert_minutes';

/// Seuils proposés dans les paramètres (minutes).
const envoiAlertThresholdChoices = [3, 5, 10, 15];

/// Seuil par défaut avant alerte (minutes).
const defaultEnvoiAlertThresholdMinutes = 5;

/// Intervalle de rappel (son + vibration) tant qu'un envoi reste en retard.
const envoiAlertRepeatInterval = Duration(minutes: 1);

/// Délai, en minutes, au-delà duquel un envoi en attente déclenche l'alerte
/// du gérant. Réglage propre à l'appareil.
final envoiAlertThresholdProvider =
    NotifierProvider<EnvoiAlertThresholdNotifier, int>(
      EnvoiAlertThresholdNotifier.new,
    );

class EnvoiAlertThresholdNotifier extends Notifier<int> {
  @override
  int build() {
    final stored = ref.watch(sharedPreferencesProvider).getInt(_thresholdKey);
    return stored != null && stored > 0
        ? stored
        : defaultEnvoiAlertThresholdMinutes;
  }

  Future<void> setMinutes(int minutes) async {
    await ref.read(sharedPreferencesProvider).setInt(_thresholdKey, minutes);
    state = minutes;
  }
}

/// Horloge injectable (surchargée dans les tests).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Battement régulier qui fait avancer les chronos et réévalue l'alerte.
final envoiTickerProvider = StreamProvider<DateTime>((ref) async* {
  final clock = ref.watch(clockProvider);
  yield clock();
  yield* Stream.periodic(const Duration(seconds: 15), (_) => clock());
});

/// Instant « maintenant » courant, rafraîchi par [envoiTickerProvider].
final envoiNowProvider = Provider<DateTime>((ref) {
  return ref.watch(envoiTickerProvider).valueOrNull ??
      ref.watch(clockProvider)();
});

/// Envois en attente de validation de l'établissement courant, du plus
/// ancien au plus récent.
final pendingEnvoisProvider = StreamProvider<List<CommandeEnvoiEntity>>((ref) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value(const []);
  return ref
      .watch(commandeRepositoryProvider)
      .watchPendingEnvois(establishmentId: establishment.id);
});

/// Date de soumission de l'envoi en attente le plus ancien, par commande.
final oldestPendingEnvoiByCommandeProvider = Provider<Map<String, DateTime>>((
  ref,
) {
  final envois = ref.watch(pendingEnvoisProvider).valueOrNull ?? const [];
  final result = <String, DateTime>{};
  for (final envoi in envois) {
    final current = result[envoi.commandeId];
    if (current == null || envoi.createdAt.isBefore(current)) {
      result[envoi.commandeId] = envoi.createdAt;
    }
  }
  return result;
});

/// Envoi en attente depuis plus longtemps que le seuil.
class OverdueEnvoi {
  const OverdueEnvoi({
    required this.envoi,
    required this.commande,
    required this.waiting,
  });

  final CommandeEnvoiEntity envoi;

  /// `null` si la commande n'est pas (encore) synchronisée localement.
  final CommandeEntity? commande;
  final Duration waiting;

  String get commandeLabel {
    final context = commande?.context?.trim();
    if (context != null && context.isNotEmpty) return context;
    return commande?.reference ?? 'Commande';
  }
}

/// Durée d'attente lisible : « 45 s », « 7 min », « 1 h 05 ».
String formatEnvoiWaiting(Duration waiting) {
  if (waiting.isNegative) return '0 min';
  if (waiting.inMinutes < 1) return '${waiting.inSeconds} s';
  if (waiting.inHours < 1) return '${waiting.inMinutes} min';
  final minutes = (waiting.inMinutes % 60).toString().padLeft(2, '0');
  return '${waiting.inHours} h $minutes';
}

/// Envois en retard de validation, du plus ancien au plus récent. Toujours
/// vide pour un agent : seuls le gérant et le propriétaire valident.
final overdueEnvoisProvider = Provider<List<OverdueEnvoi>>((ref) {
  if (!ref.watch(canValidateOrderLinesProvider)) return const [];
  final envois = ref.watch(pendingEnvoisProvider).valueOrNull ?? const [];
  if (envois.isEmpty) return const [];

  final now = ref.watch(envoiNowProvider);
  final threshold = Duration(minutes: ref.watch(envoiAlertThresholdProvider));
  final commandes = {
    for (final c in ref.watch(commandesProvider).valueOrNull ?? const [])
      c.id: c,
  };

  return [
    for (final envoi in envois)
      if (now.difference(envoi.createdAt) >= threshold)
        OverdueEnvoi(
          envoi: envoi,
          commande: commandes[envoi.commandeId],
          waiting: now.difference(envoi.createdAt),
        ),
  ];
});

/// Décide quand sonner/vibrer : dès qu'un envoi franchit le seuil, puis
/// toutes les [repeatInterval] tant qu'au moins un envoi reste en retard.
class EnvoiAlertScheduler {
  EnvoiAlertScheduler({this.repeatInterval = envoiAlertRepeatInterval});

  final Duration repeatInterval;
  final Set<String> _alertedIds = {};
  DateTime? _lastAlertAt;

  /// Renvoie `true` si une alerte sonore doit être émise maintenant.
  bool shouldAlert(Iterable<String> overdueIds, DateTime now) {
    final ids = overdueIds.toSet();
    // Oublie les envois validés/rejetés pour qu'un futur retard ressonne.
    _alertedIds.retainAll(ids);
    if (ids.isEmpty) {
      _lastAlertAt = null;
      return false;
    }
    final hasNew = ids.any((id) => !_alertedIds.contains(id));
    final last = _lastAlertAt;
    final repeatDue = last == null || now.difference(last) >= repeatInterval;
    if (!hasNew && !repeatDue) return false;
    _alertedIds.addAll(ids);
    _lastAlertAt = now;
    return true;
  }
}
