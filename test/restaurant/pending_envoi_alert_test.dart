import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/features/establishment/presentation/providers/establishment_providers.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';
import 'package:auto_mobile_software/features/restaurant/presentation/providers/commande_providers.dart';
import 'package:auto_mobile_software/features/restaurant/presentation/providers/pending_envoi_alert_providers.dart';
import 'package:auto_mobile_software/features/settings/presentation/providers/locale_provider.dart';

/// Chrono et alerte des envois en attente de validation par le gérant.
void main() {
  const est = 'est-1';

  group('watchPendingEnvois', () {
    late AppDatabase database;
    late CommandeRepositoryImpl commandes;

    setUp(() {
      database = AppDatabase(NativeDatabase.memory());
      commandes = CommandeRepositoryImpl(database: database);
    });

    tearDown(() async => database.close());

    test('ne renvoie que les envois en attente, du plus ancien au plus '
        'récent', () async {
      final plat = await ProduitRepositoryImpl(database: database)
          .createProduit(
            establishmentId: est,
            name: 'Poulet',
            price: 1000,
            currency: AppCurrency.cdf,
            stock: 50,
          );
      final commande = await commandes.createCommande(establishmentId: est);
      Future<CommandeEnvoiEntity> envoi({required bool auto}) =>
          commandes.submitEnvoi(
            establishmentId: est,
            commandeId: commande.id,
            requests: [CommandeEnvoiRequest(produitId: plat.id, quantity: 1)],
            createdByMemberId: 'agent-a',
            autoValidate: auto,
          );

      final first = await envoi(auto: false);
      await envoi(auto: true); // Validé d'office : pas en attente.
      final second = await envoi(auto: false);

      var pending = await commandes
          .watchPendingEnvois(establishmentId: est)
          .first;
      expect(pending.map((e) => e.id), [first.id, second.id]);

      await commandes.validateEnvoi(
        establishmentId: est,
        envoiId: first.id,
        validatedByMemberId: 'gerant',
      );
      pending = await commandes.watchPendingEnvois(establishmentId: est).first;
      expect(pending.map((e) => e.id), [second.id]);

      expect(
        await commandes.watchPendingEnvois(establishmentId: 'autre').first,
        isEmpty,
      );
    });
  });

  group('EnvoiAlertScheduler', () {
    final t0 = DateTime(2026, 12, 2, 12);

    test('sonne au franchissement du seuil puis chaque minute', () {
      final scheduler = EnvoiAlertScheduler();
      expect(scheduler.shouldAlert(const [], t0), isFalse);
      expect(scheduler.shouldAlert(['a'], t0), isTrue);
      expect(
        scheduler.shouldAlert(['a'], t0.add(const Duration(seconds: 15))),
        isFalse,
      );
      expect(
        scheduler.shouldAlert(['a'], t0.add(const Duration(seconds: 45))),
        isFalse,
      );
      expect(
        scheduler.shouldAlert(['a'], t0.add(const Duration(seconds: 60))),
        isTrue,
      );
    });

    test('un nouvel envoi en retard sonne immédiatement', () {
      final scheduler = EnvoiAlertScheduler();
      expect(scheduler.shouldAlert(['a'], t0), isTrue);
      expect(
        scheduler.shouldAlert(['a', 'b'], t0.add(const Duration(seconds: 15))),
        isTrue,
      );
    });

    test('se réarme une fois tous les envois validés', () {
      final scheduler = EnvoiAlertScheduler();
      expect(scheduler.shouldAlert(['a'], t0), isTrue);
      expect(scheduler.shouldAlert(const [], t0), isFalse);
      expect(
        scheduler.shouldAlert(['a'], t0.add(const Duration(seconds: 5))),
        isTrue,
      );
    });
  });

  test('formatEnvoiWaiting', () {
    expect(formatEnvoiWaiting(const Duration(seconds: 42)), '42 s');
    expect(
      formatEnvoiWaiting(const Duration(minutes: 7, seconds: 50)),
      '7 min',
    );
    expect(formatEnvoiWaiting(const Duration(hours: 1, minutes: 5)), '1 h 05');
  });

  group('overdueEnvoisProvider', () {
    final now = DateTime(2026, 12, 2, 12);

    CommandeEnvoiEntity envoi(String id, Duration age) => CommandeEnvoiEntity(
      id: id,
      commandeId: 'cmd-$id',
      number: 1,
      type: CommandeEnvoiType.ajout,
      status: CommandeEnvoiStatus.enAttente,
      items: const [],
      createdAt: now.subtract(age),
      updatedAt: now.subtract(age),
    );

    Future<ProviderContainer> container({
      required bool canValidate,
      Map<String, Object> prefs = const {},
    }) async {
      SharedPreferences.setMockInitialValues(prefs);
      final sharedPrefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(sharedPrefs),
          canValidateOrderLinesProvider.overrideWithValue(canValidate),
          envoiNowProvider.overrideWithValue(now),
          commandesProvider.overrideWith((ref) => Stream.value(const [])),
          pendingEnvoisProvider.overrideWith(
            (ref) => Stream.value([
              envoi('old', const Duration(minutes: 6)),
              envoi('limit', const Duration(minutes: 5)),
              envoi('fresh', const Duration(minutes: 2)),
            ]),
          ),
        ],
      );
      addTearDown(c.dispose);
      await c.read(pendingEnvoisProvider.future);
      return c;
    }

    test('retient les envois au-delà du seuil (5 min par défaut)', () async {
      final c = await container(canValidate: true);
      final overdue = c.read(overdueEnvoisProvider);
      expect(overdue.map((o) => o.envoi.id), ['old', 'limit']);
      expect(overdue.first.waiting, const Duration(minutes: 6));
      expect(overdue.first.commandeLabel, 'Commande');
    });

    test('respecte le seuil réglé', () async {
      final c = await container(
        canValidate: true,
        prefs: {'envoi_validation_alert_minutes': 10},
      );
      expect(c.read(envoiAlertThresholdProvider), 10);
      expect(c.read(overdueEnvoisProvider), isEmpty);

      await c.read(envoiAlertThresholdProvider.notifier).setMinutes(3);
      expect(c.read(overdueEnvoisProvider), hasLength(2));
    });

    test('toujours vide pour un agent', () async {
      final c = await container(canValidate: false);
      expect(c.read(overdueEnvoisProvider), isEmpty);
    });
  });
}
