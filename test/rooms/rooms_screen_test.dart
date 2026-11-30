import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/core/domain/business_category.dart';
import 'package:auto_mobile_software/core/l10n/app_localizations.dart';
import 'package:auto_mobile_software/core/providers/database_provider.dart';
import 'package:auto_mobile_software/core/routing/routes.dart';
import 'package:auto_mobile_software/features/establishment/domain/models/establishment.dart';
import 'package:auto_mobile_software/features/establishment/presentation/providers/establishment_providers.dart';
import 'package:auto_mobile_software/features/rooms/presentation/screens/room_category_form_screen.dart';
import 'package:auto_mobile_software/features/rooms/presentation/screens/room_form_screen.dart';
import 'package:auto_mobile_software/features/rooms/presentation/screens/rooms_screen.dart';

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
        canManageCatalogProvider.overrideWithValue(true),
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
          initialLocation: Routes.rooms,
          routes: [
            GoRoute(
              path: Routes.rooms,
              builder: (context, state) => const RoomsScreen(),
            ),
            GoRoute(
              path: Routes.roomNew,
              builder: (context, state) => const RoomFormScreen(),
            ),
            GoRoute(
              path: Routes.roomCategoryNew,
              builder: (context, state) => const RoomCategoryFormScreen(),
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('workflow Chambres : catégorie suggérée puis chambre visible', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    await _pump(tester, database);

    expect(find.text('Séjours'), findsOneWidget);
    expect(find.text('Chambres'), findsWidgets);
    expect(find.text('Clients'), findsOneWidget);
    expect(find.text('Rapports'), findsOneWidget);
    expect(find.text('Plus'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(ListTile, 'Ajouter une chambre'),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(ListTile, 'Ajouter une catégorie'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(ListTile, 'Ajouter une catégorie'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catégorie A'));
    await tester.tap(find.byKey(const Key('room_category_submit_button')));
    await tester.pumpAndSettle();
    expect(find.text('Catégorie A'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Ajouter une chambre'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('room_name_field')),
      'Chambre 101',
    );
    await tester.tap(find.byKey(const Key('room_submit_button')));
    await tester.pumpAndSettle();

    expect(find.text('Chambre 101'), findsOneWidget);
    expect(find.text('Libre'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump(const Duration(milliseconds: 1));
  });
}
