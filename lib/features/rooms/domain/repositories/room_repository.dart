import '../entities/room_category_entity.dart';
import '../entities/room_entity.dart';

abstract class RoomRepository {
  Stream<List<RoomCategoryEntity>> watchCategories({
    required String establishmentId,
  });

  Stream<List<RoomEntity>> watchRooms({required String establishmentId});

  Future<RoomCategoryEntity?> getCategory({
    required String establishmentId,
    required String id,
  });

  Future<RoomEntity?> getRoom({
    required String establishmentId,
    required String id,
  });

  Future<RoomCategoryEntity> createCategory({
    required String establishmentId,
    required String name,
  });

  Future<RoomCategoryEntity> updateCategory({
    required String establishmentId,
    required String id,
    required String name,
  });

  Future<void> deleteCategory({
    required String establishmentId,
    required String id,
  });

  Future<RoomEntity> createRoom({
    required String establishmentId,
    String? categoryId,
    required String name,
    required RoomStatus status,
  });

  Future<RoomEntity> updateRoom({
    required String establishmentId,
    required String id,
    String? categoryId,
    required String name,
    required RoomStatus status,
  });

  Future<void> deleteRoom({
    required String establishmentId,
    required String id,
  });
}
