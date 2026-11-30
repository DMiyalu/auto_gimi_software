import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../../../restaurant/domain/entities/commande_entity.dart';
import '../../domain/entities/caisse_session_entity.dart';
import '../../domain/repositories/caisse_repository.dart';
import '../caisse_session_store.dart';

class CaisseRepositoryImpl implements CaisseRepository {
  CaisseRepositoryImpl({required AppDatabase database}) : _db = database;

  final AppDatabase _db;

  @override
  Stream<List<CaisseSessionEntity>> watchSessions({
    required String establishmentId,
  }) {
    final query = _db.select(_db.caisseSessions)
      ..where(
        (s) =>
            s.establishmentId.equals(establishmentId) &
            s.isDeleted.equals(false),
      )
      ..orderBy([(s) => OrderingTerm.desc(s.openedAt)]);
    return query.watch().map((rows) => rows.map(_fromDrift).toList());
  }

  @override
  Stream<CaisseSessionEntity?> watchCurrentSession({
    required String establishmentId,
  }) {
    final query = _db.select(_db.caisseSessions)
      ..where(
        (s) =>
            s.establishmentId.equals(establishmentId) &
            s.statut.equals(CaisseSessionStatus.ouverte) &
            s.isDeleted.equals(false),
      )
      ..orderBy([(s) => OrderingTerm.asc(s.openedAt)])
      ..limit(1);
    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _fromDrift(row),
    );
  }

  @override
  Stream<CaisseSessionSummary> watchCurrentSummary({
    required String establishmentId,
  }) {
    // Se rafraîchit à chaque changement des commandes ou des sessions.
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.commandes, _db.caisseSessions},
        )
        .watch()
        .asyncMap((_) => _computeSummary(establishmentId));
  }

  Future<CaisseSessionSummary> _computeSummary(String establishmentId) async {
    final open = await CaisseSessionStore.openSessions(_db, establishmentId);
    final paid = open.isEmpty
        ? const <Commande>[]
        : await _paidOrders(establishmentId, open.map((s) => s.id).toList());
    final unsettled =
        await (_db.select(_db.commandes)..where(
              (c) =>
                  c.establishmentId.equals(establishmentId) &
                  c.isDeleted.equals(false) &
                  c.statut.isIn([
                    CommandeStatus.enCours,
                    CommandeStatus.aPayer,
                  ]),
            ))
            .get();
    return _summarize(paid, unsettledCount: unsettled.length);
  }

  Future<List<Commande>> _paidOrders(
    String establishmentId,
    List<String> sessionIds,
  ) {
    return (_db.select(_db.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.isDeleted.equals(false) &
              c.statut.equals(CommandeStatus.cloturee) &
              c.caisseSessionId.isIn(sessionIds),
        ))
        .get();
  }

  CaisseSessionSummary _summarize(
    List<Commande> paid, {
    required int unsettledCount,
  }) {
    final byMethod = <String, double>{};
    var total = 0.0;
    for (final commande in paid) {
      total += commande.montantTotal;
      final method = commande.paymentMethod ?? CommandePaymentMethod.cash.value;
      byMethod.update(
        method,
        (value) => value + commande.montantTotal,
        ifAbsent: () => commande.montantTotal,
      );
    }
    return CaisseSessionSummary(
      totalAmount: total,
      ordersCount: paid.length,
      amountByPaymentMethod: byMethod,
      unsettledOrdersCount: unsettledCount,
    );
  }

  @override
  Future<CaisseSessionEntity> closeCurrentSession({
    required String establishmentId,
    required double declaredAmount,
    String? note,
    String? closedByMemberId,
  }) async {
    if (declaredAmount < 0) {
      throw ArgumentError('Le montant encaissé ne peut pas être négatif.');
    }
    final now = DateTime.now();
    late String closedId;

    await _db.transaction(() async {
      var open = await CaisseSessionStore.openSessions(_db, establishmentId);
      if (open.isEmpty) {
        // Aucun encaissement depuis la dernière clôture : on clôture quand
        // même une activité vide, pour tracer la journée.
        await CaisseSessionStore.openNewSession(
          _db,
          establishmentId,
          memberId: closedByMemberId,
          now: now,
        );
        open = await CaisseSessionStore.openSessions(_db, establishmentId);
      }
      final main = open.first;
      closedId = main.id;

      // Fusionne d'éventuelles sessions ouvertes en parallèle (hors-ligne).
      for (final duplicate in open.skip(1)) {
        await (_db.update(_db.commandes)..where(
              (c) =>
                  c.establishmentId.equals(establishmentId) &
                  c.caisseSessionId.equals(duplicate.id),
            ))
            .write(
              CommandesCompanion(
                caisseSessionId: Value(main.id),
                updatedAt: Value(now),
                isDirty: const Value(true),
              ),
            );
        await (_db.update(
          _db.caisseSessions,
        )..where((s) => s.id.equals(duplicate.id))).write(
          CaisseSessionsCompanion(
            isDeleted: const Value(true),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
      }

      final paid = await _paidOrders(establishmentId, [main.id]);
      final summary = _summarize(paid, unsettledCount: 0);
      await (_db.update(
        _db.caisseSessions,
      )..where((s) => s.id.equals(main.id))).write(
        CaisseSessionsCompanion(
          statut: const Value(CaisseSessionStatus.cloturee),
          closedAt: Value(now),
          closedByMemberId: Value(closedByMemberId),
          montantTheorique: Value(summary.totalAmount),
          montantDeclare: Value(declaredAmount),
          ecart: Value(declaredAmount - summary.totalAmount),
          nombreCommandes: Value(summary.ordersCount),
          detailParModeJson: Value(
            CaisseSessionEntity.encodeBreakdown(summary.amountByPaymentMethod),
          ),
          note: Value(_blankToNull(note)),
          updatedAt: Value(now),
          isDirty: const Value(true),
        ),
      );

      // L'activité suivante démarre immédiatement.
      await CaisseSessionStore.openNewSession(
        _db,
        establishmentId,
        memberId: closedByMemberId,
        now: now.add(const Duration(milliseconds: 1)),
      );
    });

    final row = await (_db.select(
      _db.caisseSessions,
    )..where((s) => s.id.equals(closedId))).getSingle();
    return _fromDrift(row);
  }

  CaisseSessionEntity _fromDrift(CaisseSession row) {
    return CaisseSessionEntity(
      id: row.id,
      number: row.numero,
      status: row.statut,
      openedAt: row.openedAt,
      openedByMemberId: row.openedByMemberId,
      closedAt: row.closedAt,
      closedByMemberId: row.closedByMemberId,
      theoreticalAmount: row.montantTheorique,
      declaredAmount: row.montantDeclare,
      difference: row.ecart,
      ordersCount: row.nombreCommandes,
      amountByPaymentMethod: CaisseSessionEntity.decodeBreakdown(
        row.detailParModeJson,
      ),
      note: row.note,
    );
  }

  String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
