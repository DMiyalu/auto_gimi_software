import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/features/caisse/data/caisse_session_store.dart';
import 'package:auto_mobile_software/features/caisse/data/repositories/caisse_repository_impl.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_entity.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

const _est = 'est-1';

void main() {
  late AppDatabase database;
  late CommandeRepositoryImpl commandes;
  late CaisseRepositoryImpl caisse;
  late String produitId;

  setUp(() async {
    database = AppDatabase(NativeDatabase.memory());
    commandes = CommandeRepositoryImpl(database: database);
    caisse = CaisseRepositoryImpl(database: database);
    produitId = (await ProduitRepositoryImpl(database: database).createProduit(
      establishmentId: _est,
      name: 'Poulet',
      price: 5000,
      currency: AppCurrency.cdf,
      stock: 100,
    )).id;
  });

  tearDown(() async => database.close());

  Future<CommandeEntity> paidOrder(
    int quantity, {
    CommandePaymentMethod method = CommandePaymentMethod.cash,
  }) async {
    final commande = await commandes.createCommande(establishmentId: _est);
    await commandes.submitEnvoi(
      establishmentId: _est,
      commandeId: commande.id,
      requests: [
        CommandeEnvoiRequest(produitId: produitId, quantity: quantity),
      ],
      autoValidate: true,
    );
    await commandes.registerPayment(
      establishmentId: _est,
      commandeId: commande.id,
      paymentMethod: method,
      actorMemberId: 'gerant-1',
    );
    return (await commandes
        .watchCommande(establishmentId: _est, id: commande.id)
        .first)!;
  }

  test(
    'le premier encaissement ouvre une session et y rattache la commande',
    () async {
      expect(
        await caisse.watchCurrentSession(establishmentId: _est).first,
        isNull,
      );

      final commande = await paidOrder(2);

      final session = await caisse
          .watchCurrentSession(establishmentId: _est)
          .first;
      expect(session, isNotNull);
      expect(session!.number, 1);
      expect(session.openedByMemberId, 'gerant-1');
      expect(commande.caisseSessionId, session.id);
      expect(commande.paidAt, isNotNull);
    },
  );

  test('le résumé en direct cumule les encaissements par mode', () async {
    await paidOrder(2);
    await paidOrder(1, method: CommandePaymentMethod.mpesa);
    await commandes.createCommande(establishmentId: _est); // non soldée

    final summary = await caisse
        .watchCurrentSummary(establishmentId: _est)
        .first;
    expect(summary.totalAmount, 15000);
    expect(summary.ordersCount, 2);
    expect(summary.amountByPaymentMethod, {'cash': 10000, 'm_pesa': 5000});
    expect(summary.unsettledOrdersCount, 1);
  });

  test(
    'la clôture fige théorique, déclaré et écart puis ouvre la session suivante',
    () async {
      await paidOrder(3);

      final closed = await caisse.closeCurrentSession(
        establishmentId: _est,
        declaredAmount: 14000,
        note: 'Manque 1000',
        closedByMemberId: 'gerant-1',
      );

      expect(closed.isClosed, isTrue);
      expect(closed.theoreticalAmount, 15000);
      expect(closed.declaredAmount, 14000);
      expect(closed.difference, -1000);
      expect(closed.ordersCount, 1);
      expect(closed.amountByPaymentMethod, {'cash': 15000});
      expect(closed.note, 'Manque 1000');
      expect(closed.closedAt, isNotNull);

      final next = await caisse
          .watchCurrentSession(establishmentId: _est)
          .first;
      expect(next, isNotNull);
      expect(next!.number, 2);

      // Les nouvelles commandes comptent pour l'activité suivante.
      final later = await paidOrder(1);
      expect(later.caisseSessionId, next.id);
      final summary = await caisse
          .watchCurrentSummary(establishmentId: _est)
          .first;
      expect(summary.totalAmount, 5000);

      final history = await caisse.watchSessions(establishmentId: _est).first;
      expect(history.where((s) => s.isClosed), hasLength(1));
    },
  );

  test('fusionne les sessions ouvertes en parallèle à la clôture', () async {
    final first = await paidOrder(1);
    // Simule une seconde session ouverte hors-ligne sur un autre appareil.
    final otherId = await CaisseSessionStore.openNewSession(database, _est);
    final other = await commandes.createCommande(establishmentId: _est);
    await commandes.registerPayment(
      establishmentId: _est,
      commandeId: other.id,
    );
    await (database.update(
      database.commandes,
    )..where((c) => c.id.equals(other.id))).write(
      CommandesCompanion(
        caisseSessionId: Value(otherId),
        montantTotal: const Value(2000),
      ),
    );

    final closed = await caisse.closeCurrentSession(
      establishmentId: _est,
      declaredAmount: 7000,
    );

    expect(closed.id, first.caisseSessionId);
    expect(closed.theoreticalAmount, 7000);
    expect(closed.difference, 0);
    final history = await caisse.watchSessions(establishmentId: _est).first;
    expect(history.map((s) => s.id), isNot(contains(otherId)));
  });

  test('une clôture sans encaissement trace une activité vide', () async {
    final closed = await caisse.closeCurrentSession(
      establishmentId: _est,
      declaredAmount: 0,
    );
    expect(closed.theoreticalAmount, 0);
    expect(closed.ordersCount, 0);
  });
}
