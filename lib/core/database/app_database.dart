import 'package:drift/drift.dart';

import 'database_connection/connection.dart';

import '../domain/enums.dart';
import 'converters/enum_converters.dart';
import 'tables/alertes_entretien_table.dart';
import 'tables/caisse_sessions_table.dart';
import 'tables/catalog_services_table.dart';
import 'tables/categories_table.dart';
import 'tables/clients_table.dart';
import 'tables/commande_envois_table.dart';
import 'tables/commandes_table.dart';
import 'tables/factures_table.dart';
import 'tables/inventaires_table.dart';
import 'tables/jetons_table.dart';
import 'tables/ligne_commandes_table.dart';
import 'tables/ligne_inventaires_table.dart';
import 'tables/ligne_prestations_table.dart';
import 'tables/notification_queue_table.dart';
import 'tables/paiements_table.dart';
import 'tables/prestations_table.dart';
import 'tables/product_categories_table.dart';
import 'tables/produits_table.dart';
import 'tables/room_categories_table.dart';
import 'tables/rooms_table.dart';
import 'tables/sync_state_table.dart';
import 'tables/vehicules_table.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Clients,
    Vehicules,
    Categories,
    CatalogServices,
    ProductCategories,
    Produits,
    RoomCategories,
    Rooms,
    Commandes,
    LigneCommandes,
    CommandeEnvois,
    CaisseSessions,
    Factures,
    Paiements,
    Inventaires,
    LigneInventaires,
    Prestations,
    LignePrestations,
    Jetons,
    AlertesEntretien,
    NotificationQueue,
    SyncState,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 19;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      if (from < 3) {
        await _createProductTablesIfMissing(m);
      }
      if (from < 5) {
        await _ensureCatalogItemSchema(m);
      }
      if (from < 6) {
        await _migrateGarageSchema(m);
      }
      if (from < 7) {
        await _addClientProfileColumns(m);
      }
      if (from < 8) {
        await _addProductStockColumn(m);
      }
      if (from < 9) {
        await _addEstablishmentScopeColumns(m);
      }
      if (from < 10) {
        await _createRestaurantOrderTables(m);
      }
      if (from < 11) {
        await _createBillingTables(m);
      }
      if (from < 12) {
        await _createInventoryTables(m);
      }
      if (from < 13) {
        await _addProductStockTrackingColumn(m);
      }
      if (from < 14) {
        await _addCommandePaymentMethodColumn(m);
      }
      if (from < 15) {
        await _addProductStockAlertThresholdColumn(m);
      }
      if (from < 16) {
        await _addCommandeServedByMemberColumn(m);
      }
      if (from < 17) {
        await _createRoomTables(m);
      }
      if (from < 18) {
        await _createCommandeEnvoisTableIfMissing(m);
      }
      if (from < 19) {
        await _addCaisseSchema(m);
      }
    },
    beforeOpen: (details) async {
      if (!details.wasCreated) {
        await _createProductTablesIfMissing(Migrator(this));
        await _ensureCatalogItemSchema(Migrator(this));
        await _createRoomTablesIfMissing(Migrator(this));
        await _createCommandeEnvoisTableIfMissing(Migrator(this));
        await _createCaisseSessionsTableIfMissing(Migrator(this));
      }
    },
  );

  Future<void> _createRoomTablesIfMissing(Migrator m) async {
    final existing = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name IN ('room_categories', 'rooms')",
    ).get();
    final names = existing.map((row) => row.read<String>('name')).toSet();

    if (!names.contains('room_categories')) {
      await m.createTable(roomCategories);
    }
    if (!names.contains('rooms')) {
      await m.createTable(rooms);
    }
  }

  Future<void> _createCommandeEnvoisTableIfMissing(Migrator m) async {
    final existing = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'commande_envois'",
    ).get();
    if (existing.isEmpty) await m.createTable(commandeEnvois);
  }

  /// Caisse : table des sessions + rattachement des commandes payées.
  Future<void> _addCaisseSchema(Migrator m) async {
    await _createCaisseSessionsTableIfMissing(m);
    final info = await customSelect('PRAGMA table_info(commandes)').get();
    final columns = info.map((row) => row.read<String>('name')).toSet();
    if (!columns.contains('paid_at')) {
      await m.addColumn(commandes, commandes.paidAt);
    }
    if (!columns.contains('caisse_session_id')) {
      await m.addColumn(commandes, commandes.caisseSessionId);
    }
  }

  Future<void> _createCaisseSessionsTableIfMissing(Migrator m) async {
    final existing = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name = 'caisse_sessions'",
    ).get();
    if (existing.isEmpty) await m.createTable(caisseSessions);
  }

  Future<void> _createProductTablesIfMissing(Migrator m) async {
    final existing = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name IN ('product_categories', 'produits')",
    ).get();
    final names = existing.map((row) => row.read<String>('name')).toSet();

    if (!names.contains('product_categories')) {
      await m.createTable(productCategories);
    }
    if (!names.contains('produits')) {
      await m.createTable(produits);
    }
  }

  /// Ajoute `devise` et rend `categorie_id` nullable (produits + services).
  Future<void> _ensureCatalogItemSchema(Migrator m) async {
    // Nettoie d'éventuelles tables temporaires d'une migration interrompue.
    await customStatement('DROP TABLE IF EXISTS tmp_for_copy_produits');
    await customStatement('DROP TABLE IF EXISTS tmp_for_copy_catalog_services');

    await _migrateCatalogTable(
      m: m,
      tableName: 'produits',
      table: produits,
      deviseColumn: produits.devise,
    );
    await _migrateCatalogTable(
      m: m,
      tableName: 'catalog_services',
      table: catalogServices,
      deviseColumn: catalogServices.devise,
    );
  }

  Future<void> _migrateCatalogTable({
    required Migrator m,
    required String tableName,
    required TableInfo table,
    required GeneratedColumn<String> deviseColumn,
  }) async {
    final info = await customSelect('PRAGMA table_info($tableName)').get();
    if (info.isEmpty) return;

    final columns = {for (final row in info) row.read<String>('name'): row};
    final hasDevise = columns.containsKey('devise');
    final categorieNotNull = columns['categorie_id']?.read<int>('notnull') == 1;

    if (hasDevise && !categorieNotNull) return;

    // Simple ADD COLUMN si seule la devise manque.
    if (!hasDevise && !categorieNotNull) {
      await m.addColumn(table, deviseColumn);
      return;
    }

    // Recréation nécessaire pour rendre categorie_id nullable
    // et/ou injecter devise (absente de l'ancienne table).
    await m.alterTable(
      TableMigration(
        table,
        newColumns: [if (!hasDevise) deviseColumn],
        columnTransformer: {
          if (!hasDevise) deviseColumn: const Constant('USD'),
        },
      ),
    );
  }

  /// Rend nullable `Vehicules.clientId/marque/modele` et
  /// `Prestations.clientId`, et étend `LignePrestations` pour supporter des
  /// lignes "produit" en plus des lignes "service". Ces 3 tables sont
  /// garanties vides (aucun repository ne les utilisait avant l'ajout de la
  /// verticale Prestation) — pas de backfill nécessaire, donc pas de
  /// vérification défensive comme `_migrateCatalogTable` : on ne l'appelle
  /// qu'une fois depuis `onUpgrade` (jamais depuis `beforeOpen`, pour ne pas
  /// reconstruire ces tables à chaque lancement une fois de vraies données
  /// présentes).
  Future<void> _migrateGarageSchema(Migrator m) async {
    await m.alterTable(TableMigration(vehicules));
    await m.alterTable(TableMigration(prestations));
    await m.alterTable(
      TableMigration(
        lignePrestations,
        newColumns: [
          lignePrestations.type,
          lignePrestations.produitId,
          lignePrestations.libelle,
        ],
        columnTransformer: {
          lignePrestations.type: const Constant('service'),
          lignePrestations.libelle: const Constant(''),
        },
      ),
    );
  }

  /// Ajoute le profil étendu du client (email, adresse, type, notes) requis
  /// par l'écran de détail — simples colonnes nullables/à défaut, ajout
  /// additif sans backfill.
  Future<void> _addClientProfileColumns(Migrator m) async {
    await m.addColumn(clients, clients.email);
    await m.addColumn(clients, clients.adresse);
    await m.addColumn(clients, clients.typeClient);
    await m.addColumn(clients, clients.notes);
  }

  /// Ajoute la quantité en stock des produits — colonne additive à défaut
  /// `0`, aucun backfill nécessaire.
  Future<void> _addProductStockColumn(Migrator m) async {
    await m.addColumn(produits, produits.stock);
  }

  /// Active le suivi de stock par défaut pour préserver le comportement des
  /// produits existants, puis laisse chaque produit désactiver ce contrôle.
  Future<void> _addProductStockTrackingColumn(Migrator m) async {
    await m.addColumn(produits, produits.stockTrackingEnabled);
  }

  /// Seuil local de notification stock faible par produit.
  Future<void> _addProductStockAlertThresholdColumn(Migrator m) async {
    await m.addColumn(produits, produits.stockAlertThreshold);
  }

  /// Mémorise le moyen choisi au moment de l'encaissement d'une commande.
  Future<void> _addCommandePaymentMethodColumn(Migrator m) async {
    await m.addColumn(commandes, commandes.paymentMethod);
  }

  /// Membre de l'équipe ayant reçu/servi la commande.
  Future<void> _addCommandeServedByMemberColumn(Migrator m) async {
    await m.addColumn(commandes, commandes.servedByMemberId);
  }

  /// Ajoute le scope tenant local. Les anciennes lignes restent avec une
  /// chaîne vide et ne seront plus affichées une fois un établissement actif
  /// sélectionné ; elles pourront être resynchronisées par établissement.
  Future<void> _addEstablishmentScopeColumns(Migrator m) async {
    await m.addColumn(clients, clients.establishmentId);
    await m.addColumn(vehicules, vehicules.establishmentId);
    await m.addColumn(categories, categories.establishmentId);
    await m.addColumn(catalogServices, catalogServices.establishmentId);
    await m.addColumn(productCategories, productCategories.establishmentId);
    await m.addColumn(produits, produits.establishmentId);
    await m.addColumn(prestations, prestations.establishmentId);
    await m.addColumn(lignePrestations, lignePrestations.establishmentId);
    await m.addColumn(jetons, jetons.establishmentId);
    await m.addColumn(alertesEntretien, alertesEntretien.establishmentId);
    await m.addColumn(notificationQueue, notificationQueue.establishmentId);
  }

  Future<void> _createRestaurantOrderTables(Migrator m) async {
    await m.createTable(commandes);
    await m.createTable(ligneCommandes);
  }

  Future<void> _createBillingTables(Migrator m) async {
    await m.createTable(factures);
    await m.createTable(paiements);
  }

  Future<void> _createInventoryTables(Migrator m) async {
    await m.createTable(inventaires);
    await m.createTable(ligneInventaires);
  }

  Future<void> _createRoomTables(Migrator m) async {
    await m.createTable(roomCategories);
    await m.createTable(rooms);
  }
}

Future<AppDatabase> openAppDatabase() async {
  final executor = await createDatabaseConnection();
  return AppDatabase(executor);
}
