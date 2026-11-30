import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/database_provider.dart';
import '../../../../core/sync/auto_sync_coordinator.dart';
import '../../../establishment/presentation/providers/establishment_providers.dart';
import '../../data/repositories/room_repository_impl.dart';
import '../../domain/entities/room_category_entity.dart';
import '../../domain/entities/room_entity.dart';
import '../../domain/repositories/room_repository.dart';

final roomRepositoryProvider = Provider<RoomRepository>((ref) {
  return RoomRepositoryImpl(database: ref.watch(databaseProvider));
});

final roomCategoriesProvider = StreamProvider<List<RoomCategoryEntity>>((ref) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value([]);
  return ref
      .watch(roomRepositoryProvider)
      .watchCategories(establishmentId: establishment.id);
});

final roomsProvider = StreamProvider<List<RoomEntity>>((ref) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return Stream.value([]);
  return ref
      .watch(roomRepositoryProvider)
      .watchRooms(establishmentId: establishment.id);
});

final roomByIdProvider = FutureProvider.family<RoomEntity?, String>((ref, id) {
  final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
  if (establishment == null) return null;
  return ref
      .watch(roomRepositoryProvider)
      .getRoom(establishmentId: establishment.id, id: id);
});

final roomCategoryByIdProvider =
    FutureProvider.family<RoomCategoryEntity?, String>((ref, id) {
      final establishment = ref.watch(currentEstablishmentProvider).valueOrNull;
      if (establishment == null) return null;
      return ref
          .watch(roomRepositoryProvider)
          .getCategory(establishmentId: establishment.id, id: id);
    });

final roomSearchQueryProvider = StateProvider<String>((ref) => '');
final roomStatusFilterProvider = StateProvider<RoomStatus?>((ref) => null);

final filteredRoomsProvider = Provider<List<RoomEntity>>((ref) {
  final rooms = ref.watch(roomsProvider).valueOrNull ?? const [];
  final query = ref.watch(roomSearchQueryProvider).trim().toLowerCase();
  final status = ref.watch(roomStatusFilterProvider);
  return rooms.where((room) {
    final matchesStatus = status == null || room.status == status;
    final matchesSearch =
        query.isEmpty ||
        room.name.toLowerCase().contains(query) ||
        (room.categoryName?.toLowerCase().contains(query) ?? false);
    return matchesStatus && matchesSearch;
  }).toList();
});

final roomControllerProvider = AsyncNotifierProvider<RoomController, void>(
  RoomController.new,
);

class RoomController extends AsyncNotifier<void> {
  @override
  Future<void> build() async {}

  String get _establishmentId {
    final establishment = ref.read(currentEstablishmentProvider).valueOrNull;
    if (establishment == null) {
      throw StateError('Établissement introuvable.');
    }
    return establishment.id;
  }

  void _ensureCanManageCatalog() {
    if (!ref.read(canManageCatalogProvider)) {
      throw StateError(
        'Seuls le propriétaire et les gérants peuvent modifier les chambres.',
      );
    }
  }

  void _schedulePush() {
    ref.read(autoSyncCoordinatorProvider).schedulePush();
  }

  Future<void> createCategory({required String name}) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .createCategory(establishmentId: establishmentId, name: name);
      _schedulePush();
    });
  }

  Future<void> updateCategory({
    required String id,
    required String name,
  }) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .updateCategory(establishmentId: establishmentId, id: id, name: name);
      _schedulePush();
    });
  }

  Future<void> deleteCategory({required String id}) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .deleteCategory(establishmentId: establishmentId, id: id);
      _schedulePush();
    });
  }

  Future<void> createRoom({
    String? categoryId,
    required String name,
    required RoomStatus status,
  }) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .createRoom(
            establishmentId: establishmentId,
            categoryId: categoryId,
            name: name,
            status: status,
          );
      _schedulePush();
    });
  }

  Future<void> updateRoom({
    required String id,
    String? categoryId,
    required String name,
    required RoomStatus status,
  }) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .updateRoom(
            establishmentId: establishmentId,
            id: id,
            categoryId: categoryId,
            name: name,
            status: status,
          );
      ref.invalidate(roomByIdProvider(id));
      _schedulePush();
    });
  }

  Future<void> deleteRoom({required String id}) async {
    final establishmentId = _establishmentId;
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      _ensureCanManageCatalog();
      await ref
          .read(roomRepositoryProvider)
          .deleteRoom(establishmentId: establishmentId, id: id);
      _schedulePush();
    });
  }
}
