import 'package:drift/drift.dart';

import 'commandes_table.dart';

/// Un « envoi » (ligne commande côté métier) : un lot de produits ajoutés,
/// modifiés ou annulés en une fois sur une commande. Les envois d'un agent
/// attendent la validation d'un gérant ; seuls les envois validés sont
/// appliqués aux `ligne_commandes` (état consolidé de la commande).
class CommandeEnvois extends Table {
  TextColumn get id => text()();
  TextColumn get establishmentId => text().withDefault(const Constant(''))();
  TextColumn get commandeId => text().references(Commandes, #id)();
  IntColumn get numero => integer().withDefault(const Constant(1))();

  /// `ajout` | `modification` | `annulation`.
  TextColumn get type => text().withDefault(const Constant('ajout'))();

  /// `en_attente` | `validee` | `rejetee`.
  TextColumn get statut => text().withDefault(const Constant('en_attente'))();

  /// JSON : `[{produitId, libelle, quantite, prixUnitaire}]`. La quantité est
  /// signée (négative pour une réduction ou une annulation).
  TextColumn get itemsJson => text().withDefault(const Constant('[]'))();
  TextColumn get createdByMemberId => text().nullable()();
  TextColumn get validatedByMemberId => text().nullable()();
  DateTimeColumn get validatedAt => dateTime().nullable()();
  DateTimeColumn get printedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
