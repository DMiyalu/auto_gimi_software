import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../../caisse/data/caisse_session_store.dart';
import '../../domain/entities/commande_entity.dart';
import '../../domain/entities/commande_envoi_entity.dart';
import '../../domain/entities/ligne_commande_entity.dart';
import '../../domain/repositories/commande_repository.dart';

class CommandeRepositoryImpl implements CommandeRepository {
  CommandeRepositoryImpl({required AppDatabase database})
    : _database = database;

  final AppDatabase _database;
  final _uuid = const Uuid();

  @override
  Stream<List<CommandeEntity>> watchCommandes({
    required String establishmentId,
    String? servedByMemberId,
  }) {
    final query = _database.select(_database.commandes)
      ..where(
        (c) =>
            c.establishmentId.equals(establishmentId) &
            c.isDeleted.equals(false),
      );
    if (servedByMemberId != null) {
      query.where((c) => c.servedByMemberId.equals(servedByMemberId));
    }
    query.orderBy([(c) => OrderingTerm.desc(c.createdAt)]);

    return query.watch().map((rows) => rows.map(_commandeFromDrift).toList());
  }

  @override
  Stream<CommandeEntity?> watchCommande({
    required String establishmentId,
    required String id,
  }) {
    final query = _database.select(_database.commandes)
      ..where(
        (c) =>
            c.establishmentId.equals(establishmentId) &
            c.id.equals(id) &
            c.isDeleted.equals(false),
      );

    return query.watchSingleOrNull().map(
      (row) => row == null ? null : _commandeFromDrift(row),
    );
  }

  @override
  Stream<List<LigneCommandeEntity>> watchLignes({
    required String establishmentId,
    required String commandeId,
  }) {
    final query = _database.select(_database.ligneCommandes)
      ..where(
        (l) =>
            l.establishmentId.equals(establishmentId) &
            l.commandeId.equals(commandeId) &
            l.isDeleted.equals(false),
      )
      ..orderBy([(l) => OrderingTerm.asc(l.createdAt)]);

    return query.watch().map((rows) => rows.map(_ligneFromDrift).toList());
  }

  @override
  Future<CommandeEntity> createCommande({
    required String establishmentId,
    String? clientId,
    String? context,
    String? servedByMemberId,
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    final reference =
        'CMD-${now.millisecondsSinceEpoch.toString().substring(6)}';

    await _database
        .into(_database.commandes)
        .insert(
          CommandesCompanion.insert(
            id: id,
            establishmentId: Value(establishmentId),
            clientId: Value(clientId),
            servedByMemberId: Value(_blankToNull(servedByMemberId)),
            reference: reference,
            statut: const Value(CommandeStatus.enCours),
            contexte: Value(_blankToNull(context)),
            createdAt: now,
            updatedAt: now,
          ),
        );

    return CommandeEntity(
      id: id,
      clientId: clientId,
      servedByMemberId: _blankToNull(servedByMemberId),
      reference: reference,
      statusKey: CommandeStatus.enCours,
      statusLabel: commandeStatusLabel(CommandeStatus.enCours),
      context: _blankToNull(context),
      totalAmount: 0,
      paymentMethod: null,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<void> addProduitLine({
    required String establishmentId,
    required String commandeId,
    required String produitId,
    int quantity = 1,
  }) async {
    if (quantity <= 0) throw ArgumentError('La quantité doit être positive.');
    await _requireEditableCommande(establishmentId, commandeId);
    final now = DateTime.now();
    await _database.transaction(() async {
      await _applyDelta(establishmentId, commandeId, produitId, quantity, now);
      await _recalculateTotal(establishmentId, commandeId, now);
    });
  }

  @override
  Future<void> removeLine({
    required String establishmentId,
    required String lineId,
  }) async {
    final line = await _requireLine(establishmentId, lineId);
    await _requireEditableCommande(establishmentId, line.commandeId);
    final now = DateTime.now();
    await _database.transaction(() async {
      await _applyDelta(
        establishmentId,
        line.commandeId,
        line.produitId,
        -line.quantite,
        now,
      );
      await _recalculateTotal(establishmentId, line.commandeId, now);
    });
  }

  @override
  Future<void> decrementLine({
    required String establishmentId,
    required String lineId,
  }) async {
    final line = await _requireLine(establishmentId, lineId);
    await _requireEditableCommande(establishmentId, line.commandeId);
    final now = DateTime.now();
    await _database.transaction(() async {
      await _applyDelta(
        establishmentId,
        line.commandeId,
        line.produitId,
        -1,
        now,
      );
      await _recalculateTotal(establishmentId, line.commandeId, now);
    });
  }

  // ---------------------------------------------------------------------
  // Envois (lignes commande métier)
  // ---------------------------------------------------------------------

  @override
  Stream<List<CommandeEnvoiEntity>> watchEnvois({
    required String establishmentId,
    required String commandeId,
  }) {
    final query = _database.select(_database.commandeEnvois)
      ..where(
        (e) =>
            e.establishmentId.equals(establishmentId) &
            e.commandeId.equals(commandeId) &
            e.isDeleted.equals(false),
      )
      ..orderBy([
        (e) => OrderingTerm.desc(e.numero),
        (e) => OrderingTerm.desc(e.createdAt),
      ]);
    return query.watch().map((rows) => rows.map(_envoiFromDrift).toList());
  }

  @override
  Stream<Map<String, int>> watchPendingEnvoiCounts({
    required String establishmentId,
  }) {
    final count = _database.commandeEnvois.id.count();
    final query = _database.selectOnly(_database.commandeEnvois)
      ..addColumns([_database.commandeEnvois.commandeId, count])
      ..where(
        _database.commandeEnvois.establishmentId.equals(establishmentId) &
            _database.commandeEnvois.statut.equals(
              CommandeEnvoiStatus.enAttente,
            ) &
            _database.commandeEnvois.isDeleted.equals(false),
      )
      ..groupBy([_database.commandeEnvois.commandeId]);
    return query.watch().map(
      (rows) => {
        for (final row in rows)
          row.read(_database.commandeEnvois.commandeId)!: row.read(count) ?? 0,
      },
    );
  }

  @override
  Stream<List<CommandeEnvoiEntity>> watchPendingEnvois({
    required String establishmentId,
  }) {
    final query = _database.select(_database.commandeEnvois)
      ..where(
        (e) =>
            e.establishmentId.equals(establishmentId) &
            e.statut.equals(CommandeEnvoiStatus.enAttente) &
            e.isDeleted.equals(false),
      )
      ..orderBy([(e) => OrderingTerm.asc(e.createdAt)]);
    return query.watch().map((rows) => rows.map(_envoiFromDrift).toList());
  }

  @override
  Future<CommandeEnvoiEntity> submitEnvoi({
    required String establishmentId,
    required String commandeId,
    required List<CommandeEnvoiRequest> requests,
    String? createdByMemberId,
    required bool autoValidate,
  }) async {
    final merged = <String, int>{};
    for (final request in requests) {
      if (request.quantity <= 0) continue;
      merged.update(
        request.produitId,
        (q) => q + request.quantity,
        ifAbsent: () => request.quantity,
      );
    }
    if (merged.isEmpty) {
      throw ArgumentError('Sélectionnez au moins un produit.');
    }
    await _requireEditableCommande(establishmentId, commandeId);

    final items = <CommandeEnvoiItem>[];
    for (final entry in merged.entries) {
      final produit = await _requireProduit(establishmentId, entry.key);
      if (produit.stockTrackingEnabled && produit.stock < entry.value) {
        throw StateError('Stock insuffisant pour ${produit.nom}.');
      }
      items.add(
        CommandeEnvoiItem(
          produitId: produit.id,
          label: produit.nom,
          quantity: entry.value,
          unitPrice: produit.prix,
        ),
      );
    }

    final now = DateTime.now();
    late String envoiId;
    await _database.transaction(() async {
      envoiId = await _insertEnvoi(
        establishmentId: establishmentId,
        commandeId: commandeId,
        type: CommandeEnvoiType.ajout,
        items: items,
        createdByMemberId: createdByMemberId,
        validated: autoValidate,
        now: now,
      );
      if (autoValidate) {
        await _applyItems(establishmentId, commandeId, items, now);
      }
    });
    return _requireEnvoi(establishmentId, envoiId);
  }

  @override
  Future<CommandeEnvoiEntity> validateEnvoi({
    required String establishmentId,
    required String envoiId,
    String? validatedByMemberId,
  }) async {
    final envoi = await _requireEnvoi(establishmentId, envoiId);
    if (envoi.isValidated) return envoi; // idempotent
    if (envoi.isRejected) throw StateError('Cet envoi a été rejeté.');
    await _requireEditableCommande(establishmentId, envoi.commandeId);

    final now = DateTime.now();
    await _database.transaction(() async {
      await _applyItems(establishmentId, envoi.commandeId, envoi.items, now);
      await (_database.update(_database.commandeEnvois)..where(
            (e) =>
                e.establishmentId.equals(establishmentId) &
                e.id.equals(envoiId),
          ))
          .write(
            CommandeEnvoisCompanion(
              statut: const Value(CommandeEnvoiStatus.validee),
              validatedByMemberId: Value(validatedByMemberId),
              validatedAt: Value(now),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );
    });
    return _requireEnvoi(establishmentId, envoiId);
  }

  @override
  Future<void> rejectEnvoi({
    required String establishmentId,
    required String envoiId,
    String? validatedByMemberId,
  }) async {
    final envoi = await _requireEnvoi(establishmentId, envoiId);
    if (envoi.isRejected) return; // idempotent
    if (envoi.isValidated) {
      throw StateError('Cet envoi est déjà validé.');
    }
    final now = DateTime.now();
    await (_database.update(_database.commandeEnvois)..where(
          (e) =>
              e.establishmentId.equals(establishmentId) & e.id.equals(envoiId),
        ))
        .write(
          CommandeEnvoisCompanion(
            statut: const Value(CommandeEnvoiStatus.rejetee),
            validatedByMemberId: Value(validatedByMemberId),
            validatedAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  @override
  Future<void> markEnvoiPrinted({
    required String establishmentId,
    required String envoiId,
  }) async {
    final now = DateTime.now();
    await (_database.update(_database.commandeEnvois)..where(
          (e) =>
              e.establishmentId.equals(establishmentId) & e.id.equals(envoiId),
        ))
        .write(
          CommandeEnvoisCompanion(
            printedAt: Value(now),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  @override
  Future<CommandeEnvoiEntity> reduceLine({
    required String establishmentId,
    required String lineId,
    bool removeAll = false,
    String? actorMemberId,
  }) async {
    final line = await _requireLine(establishmentId, lineId);
    await _requireEditableCommande(establishmentId, line.commandeId);
    final delta = removeAll ? -line.quantite : -1;
    final items = [
      CommandeEnvoiItem(
        produitId: line.produitId,
        label: line.libelle,
        quantity: delta,
        unitPrice: line.prixUnitaire,
      ),
    ];

    final now = DateTime.now();
    late String envoiId;
    await _database.transaction(() async {
      envoiId = await _insertEnvoi(
        establishmentId: establishmentId,
        commandeId: line.commandeId,
        type: CommandeEnvoiType.modification,
        items: items,
        createdByMemberId: actorMemberId,
        validated: true,
        now: now,
      );
      await _applyItems(establishmentId, line.commandeId, items, now);
    });
    return _requireEnvoi(establishmentId, envoiId);
  }

  @override
  Future<CommandeEnvoiEntity?> cancelCommande({
    required String establishmentId,
    required String commandeId,
    String? actorMemberId,
  }) async {
    await _requireCancelableCommande(establishmentId, commandeId);
    final now = DateTime.now();
    String? annulationId;

    await _database.transaction(() async {
      final lines =
          await (_database.select(_database.ligneCommandes)..where(
                (l) =>
                    l.establishmentId.equals(establishmentId) &
                    l.commandeId.equals(commandeId) &
                    l.isDeleted.equals(false),
              ))
              .get();

      // Les envois encore en attente ne seront jamais servis.
      await (_database.update(_database.commandeEnvois)..where(
            (e) =>
                e.establishmentId.equals(establishmentId) &
                e.commandeId.equals(commandeId) &
                e.statut.equals(CommandeEnvoiStatus.enAttente),
          ))
          .write(
            CommandeEnvoisCompanion(
              statut: const Value(CommandeEnvoiStatus.rejetee),
              validatedByMemberId: Value(actorMemberId),
              validatedAt: Value(now),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );

      final cancelled = [
        for (final line in lines)
          if (line.quantite > 0)
            CommandeEnvoiItem(
              produitId: line.produitId,
              label: line.libelle,
              quantity: -line.quantite,
              unitPrice: line.prixUnitaire,
            ),
      ];
      if (cancelled.isNotEmpty) {
        annulationId = await _insertEnvoi(
          establishmentId: establishmentId,
          commandeId: commandeId,
          type: CommandeEnvoiType.annulation,
          items: cancelled,
          createdByMemberId: actorMemberId,
          validated: true,
          now: now,
        );
      }

      for (final line in lines) {
        final produit =
            await (_database.select(_database.produits)..where(
                  (p) =>
                      p.establishmentId.equals(establishmentId) &
                      p.id.equals(line.produitId) &
                      p.isDeleted.equals(false),
                ))
                .getSingleOrNull();

        if (produit != null && produit.stockTrackingEnabled) {
          await (_database.update(_database.produits)..where(
                (p) =>
                    p.establishmentId.equals(establishmentId) &
                    p.id.equals(line.produitId),
              ))
              .write(
                ProduitsCompanion(
                  stock: Value(produit.stock + line.quantite),
                  updatedAt: Value(now),
                  isDirty: const Value(true),
                ),
              );
        }

        await (_database.update(_database.ligneCommandes)..where(
              (l) =>
                  l.establishmentId.equals(establishmentId) &
                  l.id.equals(line.id),
            ))
            .write(
              LigneCommandesCompanion(
                isDeleted: const Value(true),
                updatedAt: Value(now),
                isDirty: const Value(true),
              ),
            );
      }

      await (_database.update(_database.commandes)..where(
            (c) =>
                c.establishmentId.equals(establishmentId) &
                c.id.equals(commandeId),
          ))
          .write(
            CommandesCompanion(
              statut: const Value(CommandeStatus.annulees),
              montantTotal: const Value(0),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );
    });

    final id = annulationId;
    return id == null ? null : _requireEnvoi(establishmentId, id);
  }

  @override
  Future<void> markAwaitingPayment({
    required String establishmentId,
    required String commandeId,
  }) async {
    final commande = await _requireExistingCommande(
      establishmentId,
      commandeId,
    );
    if (commande.statut == CommandeStatus.aPayer) return; // idempotent
    if (commande.statut == CommandeStatus.cloturee) {
      throw StateError('Cette commande est clôturée.');
    }
    if (commande.statut == CommandeStatus.annulees) {
      throw StateError('Cette commande est annulée.');
    }
    await _requireNoPendingEnvoi(establishmentId, commandeId);

    final now = DateTime.now();
    await (_database.update(_database.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.id.equals(commandeId),
        ))
        .write(
          CommandesCompanion(
            statut: const Value(CommandeStatus.aPayer),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  @override
  Future<void> registerPayment({
    required String establishmentId,
    required String commandeId,
    CommandePaymentMethod paymentMethod = CommandePaymentMethod.cash,
    String? actorMemberId,
  }) async {
    final commande = await _requireExistingCommande(
      establishmentId,
      commandeId,
    );
    if (commande.statut == CommandeStatus.cloturee) return; // idempotent
    if (commande.statut == CommandeStatus.annulees) {
      throw StateError('Cette commande est annulée.');
    }
    await _requireNoPendingEnvoi(establishmentId, commandeId);

    final now = DateTime.now();
    await _database.transaction(() async {
      // L'encaissement compte pour l'activité (session de caisse) ouverte.
      final sessionId = await CaisseSessionStore.ensureOpenSession(
        _database,
        establishmentId,
        memberId: actorMemberId,
        now: now,
      );
      await (_database.update(_database.commandes)..where(
            (c) =>
                c.establishmentId.equals(establishmentId) &
                c.id.equals(commandeId),
          ))
          .write(
            CommandesCompanion(
              statut: const Value(CommandeStatus.cloturee),
              paymentMethod: Value(paymentMethod.value),
              paidAt: Value(now),
              caisseSessionId: Value(sessionId),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );
    });
  }

  @override
  Future<void> attachClient({
    required String establishmentId,
    required String commandeId,
    required String clientId,
  }) async {
    await _requireEditableCommande(establishmentId, commandeId);
    final now = DateTime.now();
    await (_database.update(_database.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.id.equals(commandeId),
        ))
        .write(
          CommandesCompanion(
            clientId: Value(clientId),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  @override
  Future<void> detachClient({
    required String establishmentId,
    required String commandeId,
  }) async {
    await _requireEditableCommande(establishmentId, commandeId);
    final now = DateTime.now();
    await (_database.update(_database.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.id.equals(commandeId),
        ))
        .write(
          CommandesCompanion(
            clientId: const Value(null),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  @override
  Future<void> assignServedByMember({
    required String establishmentId,
    required String commandeId,
    String? memberId,
  }) async {
    await _requireEditableCommande(establishmentId, commandeId);
    final now = DateTime.now();
    await (_database.update(_database.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.id.equals(commandeId),
        ))
        .write(
          CommandesCompanion(
            servedByMemberId: Value(_blankToNull(memberId)),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  Future<LigneCommande> _requireLine(
    String establishmentId,
    String lineId,
  ) async {
    final line =
        await (_database.select(_database.ligneCommandes)..where(
              (l) =>
                  l.establishmentId.equals(establishmentId) &
                  l.id.equals(lineId) &
                  l.isDeleted.equals(false),
            ))
            .getSingleOrNull();
    if (line == null) throw StateError('Ligne de commande introuvable.');
    return line;
  }

  Future<Produit> _requireProduit(
    String establishmentId,
    String produitId,
  ) async {
    final produit =
        await (_database.select(_database.produits)..where(
              (p) =>
                  p.establishmentId.equals(establishmentId) &
                  p.id.equals(produitId) &
                  p.isDeleted.equals(false),
            ))
            .getSingleOrNull();
    if (produit == null) throw StateError('Produit introuvable.');
    return produit;
  }

  Future<CommandeEnvoiEntity> _requireEnvoi(
    String establishmentId,
    String envoiId,
  ) async {
    final row =
        await (_database.select(_database.commandeEnvois)..where(
              (e) =>
                  e.establishmentId.equals(establishmentId) &
                  e.id.equals(envoiId) &
                  e.isDeleted.equals(false),
            ))
            .getSingleOrNull();
    if (row == null) throw StateError('Envoi introuvable.');
    return _envoiFromDrift(row);
  }

  Future<void> _requireNoPendingEnvoi(
    String establishmentId,
    String commandeId,
  ) async {
    final pending =
        await (_database.select(_database.commandeEnvois)
              ..where(
                (e) =>
                    e.establishmentId.equals(establishmentId) &
                    e.commandeId.equals(commandeId) &
                    e.statut.equals(CommandeEnvoiStatus.enAttente) &
                    e.isDeleted.equals(false),
              )
              ..limit(1))
            .get();
    if (pending.isNotEmpty) {
      throw StateError(
        'Des produits sont en attente de validation par le gérant.',
      );
    }
  }

  Future<String> _insertEnvoi({
    required String establishmentId,
    required String commandeId,
    required String type,
    required List<CommandeEnvoiItem> items,
    required String? createdByMemberId,
    required bool validated,
    required DateTime now,
  }) async {
    final numberExpression = _database.commandeEnvois.numero.max();
    final row =
        await (_database.selectOnly(_database.commandeEnvois)
              ..addColumns([numberExpression])
              ..where(
                _database.commandeEnvois.establishmentId.equals(
                      establishmentId,
                    ) &
                    _database.commandeEnvois.commandeId.equals(commandeId),
              ))
            .getSingleOrNull();
    final number = (row?.read(numberExpression) ?? 0) + 1;

    final id = _uuid.v4();
    await _database
        .into(_database.commandeEnvois)
        .insert(
          CommandeEnvoisCompanion.insert(
            id: id,
            establishmentId: Value(establishmentId),
            commandeId: commandeId,
            numero: Value(number),
            type: Value(type),
            statut: Value(
              validated
                  ? CommandeEnvoiStatus.validee
                  : CommandeEnvoiStatus.enAttente,
            ),
            itemsJson: Value(CommandeEnvoiItem.encodeList(items)),
            createdByMemberId: Value(createdByMemberId),
            validatedByMemberId: Value(validated ? createdByMemberId : null),
            validatedAt: Value(validated ? now : null),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return id;
  }

  /// Applique les produits d'un envoi validé aux lignes consolidées de la
  /// commande (stock + total). Doit être appelé dans une transaction.
  Future<void> _applyItems(
    String establishmentId,
    String commandeId,
    List<CommandeEnvoiItem> items,
    DateTime now,
  ) async {
    for (final item in items) {
      if (item.quantity == 0) continue;
      await _applyDelta(
        establishmentId,
        commandeId,
        item.produitId,
        item.quantity,
        now,
      );
    }
    await _recalculateTotal(establishmentId, commandeId, now);
  }

  /// Ajoute (delta > 0) ou retire (delta < 0) des unités d'un produit sur la
  /// ligne consolidée de la commande, et met à jour le stock en conséquence.
  Future<void> _applyDelta(
    String establishmentId,
    String commandeId,
    String produitId,
    int delta,
    DateTime now,
  ) async {
    final produit = await _requireProduit(establishmentId, produitId);
    final existingLine =
        await (_database.select(_database.ligneCommandes)..where(
              (l) =>
                  l.establishmentId.equals(establishmentId) &
                  l.commandeId.equals(commandeId) &
                  l.produitId.equals(produitId) &
                  l.isDeleted.equals(false),
            ))
            .getSingleOrNull();

    int stockChange;
    if (delta > 0) {
      if (produit.stockTrackingEnabled && produit.stock < delta) {
        throw StateError('Stock insuffisant pour ${produit.nom}.');
      }
      stockChange = -delta;
      if (existingLine == null) {
        await _database
            .into(_database.ligneCommandes)
            .insert(
              LigneCommandesCompanion.insert(
                id: _uuid.v4(),
                establishmentId: Value(establishmentId),
                commandeId: commandeId,
                produitId: produitId,
                libelle: produit.nom,
                quantite: Value(delta),
                prixUnitaire: produit.prix,
                montantLigne: produit.prix * delta,
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        final newQuantity = existingLine.quantite + delta;
        await (_database.update(_database.ligneCommandes)..where(
              (l) =>
                  l.establishmentId.equals(establishmentId) &
                  l.id.equals(existingLine.id),
            ))
            .write(
              LigneCommandesCompanion(
                quantite: Value(newQuantity),
                prixUnitaire: Value(produit.prix),
                montantLigne: Value(produit.prix * newQuantity),
                updatedAt: Value(now),
                isDirty: const Value(true),
              ),
            );
      }
    } else {
      if (existingLine == null) return;
      final removed = -delta > existingLine.quantite
          ? existingLine.quantite
          : -delta;
      stockChange = removed;
      final newQuantity = existingLine.quantite - removed;
      await (_database.update(_database.ligneCommandes)..where(
            (l) =>
                l.establishmentId.equals(establishmentId) &
                l.id.equals(existingLine.id),
          ))
          .write(
            newQuantity <= 0
                ? LigneCommandesCompanion(
                    isDeleted: const Value(true),
                    updatedAt: Value(now),
                    isDirty: const Value(true),
                  )
                : LigneCommandesCompanion(
                    quantite: Value(newQuantity),
                    montantLigne: Value(
                      existingLine.prixUnitaire * newQuantity,
                    ),
                    updatedAt: Value(now),
                    isDirty: const Value(true),
                  ),
          );
    }

    if (produit.stockTrackingEnabled && stockChange != 0) {
      await (_database.update(_database.produits)..where(
            (p) =>
                p.establishmentId.equals(establishmentId) &
                p.id.equals(produitId),
          ))
          .write(
            ProduitsCompanion(
              stock: Value(produit.stock + stockChange),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );
    }
  }

  CommandeEnvoiEntity _envoiFromDrift(CommandeEnvoi row) {
    return CommandeEnvoiEntity(
      id: row.id,
      commandeId: row.commandeId,
      number: row.numero,
      type: row.type,
      status: row.statut,
      items: CommandeEnvoiItem.decodeList(row.itemsJson),
      createdByMemberId: row.createdByMemberId,
      validatedByMemberId: row.validatedByMemberId,
      validatedAt: row.validatedAt,
      printedAt: row.printedAt,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  Future<Commande> _requireExistingCommande(
    String establishmentId,
    String commandeId,
  ) async {
    final commande =
        await (_database.select(_database.commandes)..where(
              (c) =>
                  c.establishmentId.equals(establishmentId) &
                  c.id.equals(commandeId) &
                  c.isDeleted.equals(false),
            ))
            .getSingleOrNull();
    if (commande == null) throw StateError('Commande introuvable.');
    return commande;
  }

  /// Seul le statut en_cours autorise les modifications (lignes, client).
  Future<Commande> _requireEditableCommande(
    String establishmentId,
    String commandeId,
  ) async {
    final commande = await _requireExistingCommande(
      establishmentId,
      commandeId,
    );
    if (commande.statut != CommandeStatus.enCours) {
      throw StateError(_lockedMessage(commande.statut));
    }
    return commande;
  }

  /// en_cours et à_payer autorisent l'annulation ; clôturée et annulée non.
  Future<Commande> _requireCancelableCommande(
    String establishmentId,
    String commandeId,
  ) async {
    final commande = await _requireExistingCommande(
      establishmentId,
      commandeId,
    );
    if (commande.statut == CommandeStatus.cloturee) {
      throw StateError(
        'Cette commande est clôturée : impossible de l’annuler.',
      );
    }
    if (commande.statut == CommandeStatus.annulees) {
      throw StateError('Cette commande est déjà annulée.');
    }
    return commande;
  }

  String _lockedMessage(String statut) {
    return switch (statut) {
      CommandeStatus.cloturee => 'Cette commande est clôturée.',
      CommandeStatus.annulees => 'Cette commande est annulée.',
      CommandeStatus.aPayer =>
        'La facture a été émise : la commande n’est plus modifiable.',
      _ => 'Cette commande n’est plus modifiable.',
    };
  }

  Future<void> _recalculateTotal(
    String establishmentId,
    String commandeId,
    DateTime updatedAt,
  ) async {
    final totalExpression = _database.ligneCommandes.montantLigne.sum();
    final totalRow =
        await (_database.selectOnly(_database.ligneCommandes)
              ..addColumns([totalExpression])
              ..where(
                _database.ligneCommandes.establishmentId.equals(
                      establishmentId,
                    ) &
                    _database.ligneCommandes.commandeId.equals(commandeId) &
                    _database.ligneCommandes.isDeleted.equals(false),
              ))
            .getSingleOrNull();
    final total = totalRow?.read(totalExpression) ?? 0;

    await (_database.update(_database.commandes)..where(
          (c) =>
              c.establishmentId.equals(establishmentId) &
              c.id.equals(commandeId),
        ))
        .write(
          CommandesCompanion(
            montantTotal: Value(total),
            updatedAt: Value(updatedAt),
            isDirty: const Value(true),
          ),
        );
  }

  CommandeEntity _commandeFromDrift(Commande row) {
    return CommandeEntity(
      id: row.id,
      clientId: row.clientId,
      servedByMemberId: row.servedByMemberId,
      reference: row.reference,
      statusKey: row.statut,
      statusLabel: commandeStatusLabel(row.statut),
      context: row.contexte,
      totalAmount: row.montantTotal,
      paymentMethod: row.paymentMethod == null
          ? null
          : CommandePaymentMethod.fromValue(row.paymentMethod),
      paidAt: row.paidAt,
      caisseSessionId: row.caisseSessionId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  LigneCommandeEntity _ligneFromDrift(LigneCommande row) {
    return LigneCommandeEntity(
      id: row.id,
      commandeId: row.commandeId,
      produitId: row.produitId,
      label: row.libelle,
      quantity: row.quantite,
      unitPrice: row.prixUnitaire,
      lineAmount: row.montantLigne,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  String? _blankToNull(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }
}
