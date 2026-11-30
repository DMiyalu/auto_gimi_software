import 'package:drift/drift.dart';

/// Une session de caisse (« activité ») : ouverte au premier encaissement,
/// clôturée manuellement par un gérant à tout moment. Les commandes payées
/// pendant la session y sont rattachées via `commandes.caisse_session_id`.
class CaisseSessions extends Table {
  TextColumn get id => text()();
  TextColumn get establishmentId => text().withDefault(const Constant(''))();
  IntColumn get numero => integer().withDefault(const Constant(1))();

  /// `ouverte` | `cloturee`.
  TextColumn get statut => text().withDefault(const Constant('ouverte'))();
  DateTimeColumn get openedAt => dateTime()();
  TextColumn get openedByMemberId => text().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  TextColumn get closedByMemberId => text().nullable()();

  /// Total encaissé calculé par l'application à la clôture.
  RealColumn get montantTheorique => real().nullable()();

  /// Montant réellement encaissé, saisi par le gérant.
  RealColumn get montantDeclare => real().nullable()();

  /// `montantDeclare - montantTheorique`.
  RealColumn get ecart => real().nullable()();
  IntColumn get nombreCommandes => integer().nullable()();

  /// JSON `{modePaiement: montant}` figé à la clôture.
  TextColumn get detailParModeJson => text().nullable()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
