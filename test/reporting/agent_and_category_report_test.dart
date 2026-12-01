import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/reporting/data/repositories/restaurant_reporting_repository_impl.dart';
import 'package:auto_mobile_software/features/reporting/domain/entities/agent_report_kpis.dart';
import 'package:auto_mobile_software/features/reporting/domain/entities/report_date_range.dart';
import 'package:auto_mobile_software/features/reporting/domain/services/restaurant_report_aggregator.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_entity.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

CommandeEntity _commande(
  String id, {
  required String status,
  double total = 0,
  String? servedBy,
  String? clientId,
  DateTime? createdAt,
}) {
  final at = createdAt ?? DateTime(2026, 6, 6, 10);
  return CommandeEntity(
    id: id,
    clientId: clientId,
    servedByMemberId: servedBy,
    reference: 'CMD-$id',
    statusKey: status,
    statusLabel: commandeStatusLabel(status),
    totalAmount: total,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  group('computeKpisByAgent', () {
    final range = ReportDateRange.today(DateTime(2026, 6, 6, 12));

    test('répartit CA, commandes, panier et clients par serveur', () {
      final agents = RestaurantReportAggregator.computeKpisByAgent(
        range: range,
        commandes: [
          _commande(
            '1',
            status: CommandeStatus.cloturee,
            total: 3000,
            servedBy: 'a',
            clientId: 'c1',
          ),
          _commande(
            '2',
            status: CommandeStatus.cloturee,
            total: 1000,
            servedBy: 'a',
            clientId: 'c1',
          ),
          _commande('3', status: CommandeStatus.enCours, servedBy: 'a'),
          _commande(
            '4',
            status: CommandeStatus.cloturee,
            total: 5000,
            servedBy: 'b',
            clientId: 'c2',
          ),
          _commande(
            '5',
            status: CommandeStatus.annulees,
            total: 9000,
            servedBy: 'b',
          ),
          _commande('6', status: CommandeStatus.cloturee, total: 2000),
          // Hors période : ignorée.
          _commande(
            '7',
            status: CommandeStatus.cloturee,
            total: 7000,
            servedBy: 'c',
            createdAt: DateTime(2026, 6, 1),
          ),
        ],
      );

      final byId = {for (final a in agents) a.memberId: a};
      expect(byId.keys, unorderedEquals(['a', 'b', null]));

      final a = byId['a']!;
      expect(a.revenue, 4000);
      expect(a.ordersCount, 3);
      expect(a.averageBasket, 2000);
      expect(a.clientsServed, 1);
      expect(a.valueOf(RestaurantKpi.orders), 3);

      final b = byId['b']!;
      expect(b.revenue, 5000);
      expect(b.ordersCount, 1);
      expect(byId[null]!.revenue, 2000);
    });
  });

  group('watchRevenueByCategory', () {
    late AppDatabase database;

    setUp(() => database = AppDatabase(NativeDatabase.memory()));
    tearDown(() async => database.close());

    test('somme le CA des commandes clôturées par catégorie', () async {
      const est = 'etab-1';
      final produits = ProduitRepositoryImpl(database: database);
      final commandes = CommandeRepositoryImpl(database: database);
      final plats = await produits.createCategory(
        establishmentId: est,
        name: 'Plats',
      );
      final boissons = await produits.createCategory(
        establishmentId: est,
        name: 'Boissons',
      );
      final poulet = await produits.createProduit(
        establishmentId: est,
        categoryId: plats.id,
        name: 'Poulet',
        price: 8000,
        currency: AppCurrency.cdf,
        stock: 50,
      );
      final coca = await produits.createProduit(
        establishmentId: est,
        categoryId: boissons.id,
        name: 'Coca',
        price: 2000,
        currency: AppCurrency.cdf,
        stock: 50,
      );
      final pain = await produits.createProduit(
        establishmentId: est,
        name: 'Pain',
        price: 500,
        currency: AppCurrency.cdf,
        stock: 50,
      );

      Future<String> order(List<CommandeEnvoiRequest> requests) async {
        final commande = await commandes.createCommande(establishmentId: est);
        await commandes.submitEnvoi(
          establishmentId: est,
          commandeId: commande.id,
          requests: requests,
          autoValidate: true,
        );
        return commande.id;
      }

      final paid = await order([
        CommandeEnvoiRequest(produitId: poulet.id, quantity: 2),
        CommandeEnvoiRequest(produitId: coca.id, quantity: 3),
        CommandeEnvoiRequest(produitId: pain.id, quantity: 2),
      ]);
      await commandes.registerPayment(establishmentId: est, commandeId: paid);
      // Non encaissée : exclue.
      await order([CommandeEnvoiRequest(produitId: poulet.id, quantity: 5)]);

      final items = await RestaurantReportingRepositoryImpl(database: database)
          .watchRevenueByCategory(
            establishmentId: est,
            range: ReportDateRange.today(),
          )
          .first;

      expect(items.map((i) => i.label), [
        'Plats',
        'Boissons',
        'Sans catégorie',
      ]);
      expect(items.map((i) => i.amount), [16000, 6000, 1000]);
      expect(items.first.quantity, 2);
      expect(items.first.percentage, closeTo(69.57, 0.01));
      expect(items.last.categoryId, isNull);
    });
  });
}
