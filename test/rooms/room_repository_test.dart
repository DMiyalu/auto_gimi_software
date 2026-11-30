import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:auto_mobile_software/core/database/app_database.dart';
import 'package:auto_mobile_software/features/rooms/data/repositories/room_repository_impl.dart';
import 'package:auto_mobile_software/features/rooms/domain/entities/room_entity.dart';

void main() {
  late AppDatabase database;
  late RoomRepositoryImpl repository;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = RoomRepositoryImpl(database: database);
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'crée catégories et chambres puis filtre les suppressions logiques',
    () async {
      final category = await repository.createCategory(
        establishmentId: 'hotel-1',
        name: 'Catégorie A',
      );
      expect(category.name, 'Catégorie A');

      final room = await repository.createRoom(
        establishmentId: 'hotel-1',
        categoryId: category.id,
        name: 'Chambre 101',
        status: RoomStatus.free,
      );
      expect(room.categoryName, 'Catégorie A');
      expect(room.status, RoomStatus.free);

      final updated = await repository.updateRoom(
        establishmentId: 'hotel-1',
        id: room.id,
        categoryId: category.id,
        name: 'Chambre 101',
        status: RoomStatus.occupied,
      );
      expect(updated.status, RoomStatus.occupied);

      final rooms = await repository
          .watchRooms(establishmentId: 'hotel-1')
          .first;
      expect(rooms.single.name, 'Chambre 101');
      expect(rooms.single.status, RoomStatus.occupied);

      await repository.deleteRoom(establishmentId: 'hotel-1', id: room.id);
      expect(
        await repository.watchRooms(establishmentId: 'hotel-1').first,
        isEmpty,
      );
    },
  );
}
