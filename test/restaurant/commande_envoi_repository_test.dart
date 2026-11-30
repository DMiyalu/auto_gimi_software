import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_entity.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

const _est = 'est-1';

void main() {
  late AppDatabase database;
  late CommandeRepositoryImpl repo;
  late ProduitRepositoryImpl produits;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repo = CommandeRepositoryImpl(database: database);
    produits = ProduitRepositoryImpl(database: database);
  });

  tearDown(() async => database.close());

  Future<String> createProduit(String name, double price, int stock) async {
    final produit = await produits.createProduit(
      establishmentId: _est,
      name: name,
      price: price,
      currency: AppCurrency.cdf,
      stock: stock,
    );
    return produit.id;
  }

  Future<int> stockOf(String id) async =>
      (await produits.getProduit(establishmentId: _est, id: id))!.stock;

  Future<CommandeEntity> commandeOf(String id) async =>
      (await repo.watchCommande(establishmentId: _est, id: id).first)!;

  test('createCommande enregistre le serveur', () async {
    final commande = await repo.createCommande(
      establishmentId: _est,
      context: 'Table 5',
      servedByMemberId: 'agent-1',
    );
    expect((await commandeOf(commande.id)).servedByMemberId, 'agent-1');
  });

  test('un envoi agent reste en attente sans impacter stock ni total, puis la '
      'validation du gérant l’applique', () async {
    final coca = await createProduit('Coca', 2000, 10);
    final poulet = await createProduit('Poulet', 8000, 5);
    final commande = await repo.createCommande(establishmentId: _est);

    final envoi = await repo.submitEnvoi(
      establishmentId: _est,
      commandeId: commande.id,
      requests: [
        CommandeEnvoiRequest(produitId: coca, quantity: 2),
        CommandeEnvoiRequest(produitId: poulet, quantity: 1),
      ],
      createdByMemberId: 'agent-1',
      autoValidate: false,
    );

    expect(envoi.isPending, isTrue);
    expect(envoi.number, 1);
    expect(envoi.items, hasLength(2));
    expect(await stockOf(coca), 10);
    expect((await commandeOf(commande.id)).totalAmount, 0);
    expect(await repo.watchPendingEnvoiCounts(establishmentId: _est).first, {
      commande.id: 1,
    });

    final validated = await repo.validateEnvoi(
      establishmentId: _est,
      envoiId: envoi.id,
      validatedByMemberId: 'gerant-1',
    );

    expect(validated.isValidated, isTrue);
    expect(validated.validatedByMemberId, 'gerant-1');
    expect(validated.needsPrint, isTrue);
    expect(await stockOf(coca), 8);
    expect(await stockOf(poulet), 4);
    expect((await commandeOf(commande.id)).totalAmount, 12000);
    expect(
      await repo.watchPendingEnvoiCounts(establishmentId: _est).first,
      isEmpty,
    );

    await repo.markEnvoiPrinted(establishmentId: _est, envoiId: envoi.id);
    final envois = await repo
        .watchEnvois(establishmentId: _est, commandeId: commande.id)
        .first;
    expect(envois.single.needsPrint, isFalse);
  });

  test('un envoi gérant est validé et appliqué immédiatement', () async {
    final coca = await createProduit('Coca', 2000, 10);
    final commande = await repo.createCommande(establishmentId: _est);

    final envoi = await repo.submitEnvoi(
      establishmentId: _est,
      commandeId: commande.id,
      requests: [CommandeEnvoiRequest(produitId: coca, quantity: 3)],
      createdByMemberId: 'gerant-1',
      autoValidate: true,
    );

    expect(envoi.isValidated, isTrue);
    expect(envoi.validatedByMemberId, 'gerant-1');
    expect(await stockOf(coca), 7);
    expect((await commandeOf(commande.id)).totalAmount, 6000);
  });

  test('un envoi rejeté n’est jamais appliqué', () async {
    final coca = await createProduit('Coca', 2000, 10);
    final commande = await repo.createCommande(establishmentId: _est);
    final envoi = await repo.submitEnvoi(
      establishmentId: _est,
      commandeId: commande.id,
      requests: [CommandeEnvoiRequest(produitId: coca, quantity: 3)],
      autoValidate: false,
    );

    await repo.rejectEnvoi(establishmentId: _est, envoiId: envoi.id);

    expect(await stockOf(coca), 10);
    expect(
      () => repo.validateEnvoi(establishmentId: _est, envoiId: envoi.id),
      throwsStateError,
    );
  });

  test(
    'encaissement et facture bloqués tant qu’un envoi est en attente',
    () async {
      final coca = await createProduit('Coca', 2000, 10);
      final commande = await repo.createCommande(establishmentId: _est);
      await repo.submitEnvoi(
        establishmentId: _est,
        commandeId: commande.id,
        requests: [CommandeEnvoiRequest(produitId: coca, quantity: 1)],
        autoValidate: false,
      );

      expect(
        () => repo.registerPayment(
          establishmentId: _est,
          commandeId: commande.id,
        ),
        throwsStateError,
      );
      expect(
        () => repo.markAwaitingPayment(
          establishmentId: _est,
          commandeId: commande.id,
        ),
        throwsStateError,
      );
    },
  );

  test('reduceLine trace un envoi modification et remet le stock', () async {
    final coca = await createProduit('Coca', 2000, 10);
    final commande = await repo.createCommande(establishmentId: _est);
    await repo.submitEnvoi(
      establishmentId: _est,
      commandeId: commande.id,
      requests: [CommandeEnvoiRequest(produitId: coca, quantity: 3)],
      autoValidate: true,
    );
    final line =
        (await repo
                .watchLignes(establishmentId: _est, commandeId: commande.id)
                .first)
            .single;

    final modif = await repo.reduceLine(
      establishmentId: _est,
      lineId: line.id,
      actorMemberId: 'gerant-1',
    );

    expect(modif.type, CommandeEnvoiType.modification);
    expect(modif.isValidated, isTrue);
    expect(modif.number, 2);
    expect(modif.items.single.quantity, -1);
    expect(await stockOf(coca), 8);
    expect((await commandeOf(commande.id)).totalAmount, 4000);

    await repo.reduceLine(
      establishmentId: _est,
      lineId: line.id,
      removeAll: true,
    );
    expect(await stockOf(coca), 10);
    expect(
      await repo
          .watchLignes(establishmentId: _est, commandeId: commande.id)
          .first,
      isEmpty,
    );
  });

  test(
    'l’annulation crée un envoi annulation et rejette les envois en attente',
    () async {
      final coca = await createProduit('Coca', 2000, 10);
      final commande = await repo.createCommande(establishmentId: _est);
      await repo.submitEnvoi(
        establishmentId: _est,
        commandeId: commande.id,
        requests: [CommandeEnvoiRequest(produitId: coca, quantity: 2)],
        autoValidate: true,
      );
      final pending = await repo.submitEnvoi(
        establishmentId: _est,
        commandeId: commande.id,
        requests: [CommandeEnvoiRequest(produitId: coca, quantity: 1)],
        autoValidate: false,
      );

      final annulation = await repo.cancelCommande(
        establishmentId: _est,
        commandeId: commande.id,
        actorMemberId: 'gerant-1',
      );

      expect(annulation, isNotNull);
      expect(annulation!.type, CommandeEnvoiType.annulation);
      expect(annulation.items.single.quantity, -2);
      expect(await stockOf(coca), 10);
      expect((await commandeOf(commande.id)).isCanceled, isTrue);

      final envois = await repo
          .watchEnvois(establishmentId: _est, commandeId: commande.id)
          .first;
      expect(envois.firstWhere((e) => e.id == pending.id).isRejected, isTrue);
    },
  );
}
