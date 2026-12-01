import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment_role.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/reporting/data/repositories/restaurant_reporting_repository_impl.dart';
import 'package:auto_mobile_software/features/reporting/domain/entities/report_date_range.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

/// Un agent ne voit que les commandes qu'il sert (listes et rapports) ; la
/// gestion voit tout l'établissement.
void main() {
  const est = 'est-1';
  late AppDatabase database;
  late CommandeRepositoryImpl commandes;
  late RestaurantReportingRepositoryImpl reporting;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    commandes = CommandeRepositoryImpl(database: database);
    reporting = RestaurantReportingRepositoryImpl(database: database);
  });

  tearDown(() async {
    await database.close();
  });

  test('seul le rôle agent est restreint à ses propres activités', () {
    expect(EstablishmentRole.agent.seesOnlyOwnActivities, isTrue);
    expect(EstablishmentRole.manager.seesOnlyOwnActivities, isFalse);
    expect(EstablishmentRole.owner.seesOnlyOwnActivities, isFalse);
  });

  Future<void> seedPaidOrders() async {
    final plat = await ProduitRepositoryImpl(database: database).createProduit(
      establishmentId: est,
      name: 'Poulet',
      price: 1000,
      currency: AppCurrency.cdf,
      stock: 50,
    );

    Future<void> paidOrder(String? servedBy, int quantity) async {
      final commande = await commandes.createCommande(
        establishmentId: est,
        servedByMemberId: servedBy,
      );
      await commandes.submitEnvoi(
        establishmentId: est,
        commandeId: commande.id,
        requests: [
          CommandeEnvoiRequest(produitId: plat.id, quantity: quantity),
        ],
        createdByMemberId: servedBy,
        autoValidate: true,
      );
      await commandes.registerPayment(
        establishmentId: est,
        commandeId: commande.id,
      );
    }

    await paidOrder('agent-a', 2);
    await paidOrder('agent-b', 3);
    await paidOrder(null, 1); // Historique sans serveur.
  }

  test(
    'watchCommandes filtre par serveur quand une portée est donnée',
    () async {
      await seedPaidOrders();

      final all = await commandes.watchCommandes(establishmentId: est).first;
      expect(all, hasLength(3));

      final mine = await commandes
          .watchCommandes(establishmentId: est, servedByMemberId: 'agent-a')
          .first;
      expect(mine, hasLength(1));
      expect(mine.single.servedByMemberId, 'agent-a');
      expect(mine.single.totalAmount, 2000);
    },
  );

  test('les rapports produits et catégories respectent la portée', () async {
    await seedPaidOrders();
    final range = ReportDateRange.today();

    final allSales = await reporting
        .watchProductSales(establishmentId: est, range: range)
        .first;
    expect(allSales.single.quantity, 6);

    final mySales = await reporting
        .watchProductSales(
          establishmentId: est,
          range: range,
          servedByMemberId: 'agent-b',
        )
        .first;
    expect(mySales.single.quantity, 3);
    expect(mySales.single.amount, 3000);

    final myCategories = await reporting
        .watchRevenueByCategory(
          establishmentId: est,
          range: range,
          servedByMemberId: 'agent-a',
        )
        .first;
    expect(myCategories.single.amount, 2000);

    final allCategories = await reporting
        .watchRevenueByCategory(establishmentId: est, range: range)
        .first;
    expect(allCategories.single.amount, 6000);
  });
}
