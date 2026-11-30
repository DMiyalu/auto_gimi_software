import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/core/providers/database_provider.dart';
import 'package:auto_mobile_software/features/caisse/presentation/screens/caisse_screen.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment_role.dart';
import 'package:auto_mobile_software/features/establishment/presentation/providers/establishment_providers.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

Future<AppDatabase> _seedPaidOrder() async {
  final database = AppDatabase(NativeDatabase.memory());
  final produit = await ProduitRepositoryImpl(database: database).createProduit(
    establishmentId: 'etab-1',
    name: 'Poulet',
    price: 5000,
    currency: AppCurrency.cdf,
    stock: 10,
  );
  final repo = CommandeRepositoryImpl(database: database);
  final commande = await repo.createCommande(establishmentId: 'etab-1');
  await repo.submitEnvoi(
    establishmentId: 'etab-1',
    commandeId: commande.id,
    requests: [CommandeEnvoiRequest(produitId: produit.id, quantity: 2)],
    autoValidate: true,
  );
  await repo.registerPayment(
    establishmentId: 'etab-1',
    commandeId: commande.id,
  );
  return database;
}

Future<void> _pump(
  WidgetTester tester,
  AppDatabase database,
  EstablishmentRole role,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        currentEstablishmentIdProvider.overrideWithValue('etab-1'),
        activeEstablishmentRoleProvider.overrideWithValue(role),
        establishmentMembersProvider.overrideWith((ref) => Stream.value([])),
      ],
      child: const MaterialApp(
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: [Locale('fr')],
        home: CaisseScreen(),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  testWidgets('le gérant clôture la caisse en saisissant le montant réel', (
    tester,
  ) async {
    final database = await _seedPaidOrder();
    addTearDown(database.close);
    await _pump(tester, database, EstablishmentRole.manager);

    expect(find.text('Clôturer la caisse'), findsWidgets);
    expect(find.textContaining('10'), findsWidgets);

    await tester.tap(find.text('Clôturer la caisse'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '9000');
    await tester.pumpAndSettle();
    expect(find.textContaining('Écart : −'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Clôturer'));
    await tester.pumpAndSettle();

    expect(find.text('Caisse n°1'), findsOneWidget);
    expect(find.textContaining('Activité en cours · n°2'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('un agent n’a pas accès à la caisse', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await _pump(tester, database, EstablishmentRole.agent);

    expect(
      find.text('La caisse est réservée au gérant et au propriétaire.'),
      findsOneWidget,
    );
    expect(find.text('Clôturer la caisse'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
