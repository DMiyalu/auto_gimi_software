import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/entities/caisse_session_entity.dart';

/// Accès bas niveau aux sessions de caisse, partagé entre le repository de
/// caisse et l'encaissement des commandes.
abstract final class CaisseSessionStore {
  static const _uuid = Uuid();

  /// Sessions ouvertes, la plus ancienne en premier. Normalement une seule ;
  /// plusieurs peuvent coexister après une ouverture hors-ligne sur deux
  /// appareils — elles sont fusionnées à la clôture.
  static Future<List<CaisseSession>> openSessions(
    AppDatabase db,
    String establishmentId,
  ) {
    return (db.select(db.caisseSessions)
          ..where(
            (s) =>
                s.establishmentId.equals(establishmentId) &
                s.statut.equals(CaisseSessionStatus.ouverte) &
                s.isDeleted.equals(false),
          )
          ..orderBy([(s) => OrderingTerm.asc(s.openedAt)]))
        .get();
  }

  /// Retourne l'id de la session ouverte, en l'ouvrant si nécessaire.
  static Future<String> ensureOpenSession(
    AppDatabase db,
    String establishmentId, {
    String? memberId,
    DateTime? now,
  }) async {
    final open = await openSessions(db, establishmentId);
    if (open.isNotEmpty) return open.first.id;
    return openNewSession(db, establishmentId, memberId: memberId, now: now);
  }

  static Future<String> openNewSession(
    AppDatabase db,
    String establishmentId, {
    String? memberId,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final maxNumber = db.caisseSessions.numero.max();
    final row =
        await (db.selectOnly(db.caisseSessions)
              ..addColumns([maxNumber])
              ..where(
                db.caisseSessions.establishmentId.equals(establishmentId),
              ))
            .getSingleOrNull();
    final id = _uuid.v4();
    await db
        .into(db.caisseSessions)
        .insert(
          CaisseSessionsCompanion.insert(
            id: id,
            establishmentId: Value(establishmentId),
            numero: Value((row?.read(maxNumber) ?? 0) + 1),
            statut: const Value(CaisseSessionStatus.ouverte),
            openedAt: at,
            openedByMemberId: Value(memberId),
            createdAt: at,
            updatedAt: at,
          ),
        );
    return id;
  }
}
