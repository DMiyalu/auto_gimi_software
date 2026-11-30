import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:auto_mobile_software/features/establishment/domain/models/establishment_role.dart';
import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/business_category.dart';
import 'package:auto_mobile_software/core/l10n/app_localizations.dart';
import 'package:auto_mobile_software/core/providers/database_provider.dart';
import 'package:auto_mobile_software/core/routing/routes.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment.dart';
import 'package:auto_mobile_software/features/establishment/presentation/providers/establishment_providers.dart';
import 'package:auto_mobile_software/features/restaurant/presentation/screens/new_commande_screen.dart';
import 'package:auto_mobile_software/features/rooms/data/repositories/room_repository_impl.dart';
import 'package:auto_mobile_software/features/rooms/domain/entities/room_entity.dart';

final _hotel = Establishment(
  id: 'hotel-1',
  name: 'Zuri Guest House',
  category: BusinessCategory.hotelGuestHouse,
  ownerId: 'owner-1',
  managerName: 'Jean Kalonji',
  phone: '+243900000000',
  phoneVerified: true,
  createdAt: DateTime(2026, 1, 1),
);

Future<void> _pump(WidgetTester tester, AppDatabase database) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(database),
        currentEstablishmentProvider.overrideWith(
          (ref) => Stream.value(_hotel),
        ),
        canCreateActivitiesProvider.overrideWithValue(true),
        activeEstablishmentRoleProvider.overrideWithValue(
          EstablishmentRole.manager,
        ),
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
          initialLocation: Routes.commandeNew,
          routes: [
            GoRoute(
              path: Routes.commandeNew,
              builder: (context, state) => const NewCommandeScreen(),
            ),
            GoRoute(
              path: Routes.commandeDetail,
              builder: (context, state) =>
                  const Scaffold(body: Text('Détail séjour')),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('un séjour Hotel demande une chambre plutôt qu’une table', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await RoomRepositoryImpl(database: database).createRoom(
      establishmentId: 'hotel-1',
      name: '101',
      status: RoomStatus.free,
    );

    await _pump(tester, database);

    expect(find.text('Nouveau séjour'), findsOneWidget);
    expect(find.text('Chambre'), findsOneWidget);
    expect(find.text('Table'), findsNothing);

    await tester.tap(find.text('Choisir une chambre'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '101'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Créer le séjour'));
    await tester.pumpAndSettle();

    final rows = await database.select(database.commandes).get();
    expect(rows, hasLength(1));
    expect(rows.single.contexte, 'Chambre 101');
    expect(find.text('Détail séjour'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });
}
