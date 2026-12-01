import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/app_currency.dart';
import 'package:auto_mobile_software/core/domain/business_category.dart';
import 'package:auto_mobile_software/core/l10n/app_localizations.dart';
import 'package:auto_mobile_software/core/providers/database_provider.dart';
import 'package:auto_mobile_software/core/routing/routes.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment_role.dart';
import 'package:auto_mobile_software/features/establishment/presentation/providers/establishment_providers.dart';
import 'package:auto_mobile_software/features/pilotage/presentation/providers/pilotage_providers.dart';
import 'package:auto_mobile_software/features/pilotage/presentation/screens/pilotage_dashboard_screen.dart';
import 'package:auto_mobile_software/features/produits/data/repositories/produit_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/data/repositories/commande_repository_impl.dart';
import 'package:auto_mobile_software/features/restaurant/domain/entities/commande_envoi_entity.dart';

final _establishment = Establishment(
  id: 'etab-1',
  name: 'Le Goût Parfait',
  category: BusinessCategory.restaurant,
  ownerId: 'owner-1',
  managerName: 'Jean Kalonji',
  phone: '+243900000000',
  phoneVerified: true,
  createdAt: DateTime(2026, 1, 1),
);

Future<AppDatabase> _seed() async {
  final database = AppDatabase(NativeDatabase.memory());
  final produits = ProduitRepositoryImpl(database: database);
  final commandes = CommandeRepositoryImpl(database: database);

  final poulet = await produits.createProduit(
    establishmentId: 'etab-1',
    name: 'Poulet braisé',
    price: 10000,
    currency: AppCurrency.cdf,
    stock: 50,
  );
  await produits.createProduit(
    establishmentId: 'etab-1',
    name: 'Coca',
    price: 2000,
    currency: AppCurrency.cdf,
    stock: 0,
  );

  final paid = await commandes.createCommande(
    establishmentId: 'etab-1',
    servedByMemberId: 'agent-1',
  );
  await commandes.submitEnvoi(
    establishmentId: 'etab-1',
    commandeId: paid.id,
    requests: [CommandeEnvoiRequest(produitId: poulet.id, quantity: 2)],
    autoValidate: true,
  );
  await commandes.registerPayment(
    establishmentId: 'etab-1',
    commandeId: paid.id,
  );

  final pending = await commandes.createCommande(establishmentId: 'etab-1');
  await commandes.submitEnvoi(
    establishmentId: 'etab-1',
    commandeId: pending.id,
    requests: [CommandeEnvoiRequest(produitId: poulet.id, quantity: 1)],
    autoValidate: false,
  );
  return database;
}

Future<void> _pump(
  WidgetTester tester,
  AppDatabase database,
  EstablishmentRole role,
) async {
  tester.view.physicalSize = const Size(1080, 4000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentEstablishmentProvider.overrideWith(
          (ref) => Stream.value(_establishment),
        ),
        currentEstablishmentIdProvider.overrideWithValue('etab-1'),
        databaseProvider.overrideWithValue(database),
        activeEstablishmentRoleProvider.overrideWithValue(role),
      ],
      child: MaterialApp.router(
        locale: const Locale('fr'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: GoRouter(
          initialLocation: Routes.pilotage,
          routes: [
            GoRoute(
              path: Routes.pilotage,
              builder: (_, _) => const PilotageDashboardScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues(const {});
    await initializeDateFormatting('fr');
  });

  test('currentWeekRange démarre le lundi', () {
    final range = currentWeekRange(DateTime(2026, 12, 3, 15)); // jeudi
    expect(range.start, DateTime(2026, 11, 30));
    expect(range.end, DateTime(2026, 12, 4));
  });

  testWidgets('le propriétaire voit CA, tendance, caisse, stock et serveurs', (
    tester,
  ) async {
    final database = await _seed();
    addTearDown(database.close);
    await _pump(tester, database, EstablishmentRole.owner);

    expect(find.text('CA du jour'), findsOneWidget);
    expect(find.text('CA de la semaine'), findsOneWidget);
    expect(find.text('Tendance du chiffre d’affaires'), findsOneWidget);
    expect(find.text('Caisse'), findsOneWidget);
    expect(find.text('Stock'), findsOneWidget);
    expect(find.text('Coca'), findsOneWidget); // rupture
    expect(find.text('Serveurs du jour'), findsOneWidget);
    expect(find.text('Membre retiré'), findsOneWidget); // agent-1 inconnu
    expect(find.text('Pilotage'), findsWidgets); // titre + onglet
    // 1 envoi en attente de validation.
    expect(find.text('Envois à\nvalider'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('un gérant n’a pas accès au pilotage', (tester) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await _pump(tester, database, EstablishmentRole.manager);

    expect(
      find.text('Le pilotage est réservé au propriétaire de l’établissement.'),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });
}
