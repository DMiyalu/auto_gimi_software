import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/app_database.dart';
import '../../domain/entities/room_category_entity.dart';
import '../../domain/entities/room_entity.dart';
import '../../domain/repositories/room_repository.dart';

class RoomRepositoryImpl implements RoomRepository {
  RoomRepositoryImpl({required AppDatabase database}) : _database = database;

  final AppDatabase _database;
  final _uuid = const Uuid();

  @override
  Stream<List<RoomCategoryEntity>> watchCategories({
    required String establishmentId,
  }) {
    final query = _database.select(_database.roomCategories)
      ..where(
        (c) =>
            c.establishmentId.equals(establishmentId) &
            c.isDeleted.equals(false),
      )
      ..orderBy([
        (c) => OrderingTerm.asc(c.ordre),
        (c) => OrderingTerm.asc(c.nom),
      ]);
    return query.watch().map((rows) => rows.map(_categoryFromDrift).toList());
  }

  @override
  Stream<List<RoomEntity>> watchRooms({required String establishmentId}) {
    final query =
        _database.select(_database.rooms).join([
            leftOuterJoin(
              _database.roomCategories,
              _database.roomCategories.id.equalsExp(
                    _database.rooms.categoryId,
                  ) &
                  _database.roomCategories.establishmentId.equals(
                    establishmentId,
                  ) &
                  _database.roomCategories.isDeleted.equals(false),
            ),
          ])
          ..where(
            _database.rooms.establishmentId.equals(establishmentId) &
                _database.rooms.isDeleted.equals(false),
          )
          ..orderBy([OrderingTerm.asc(_database.rooms.name)]);

    return query.watch().map((rows) {
      return rows.map((row) {
        final room = row.readTable(_database.rooms);
        final category = row.readTableOrNull(_database.roomCategories);
        return _roomFromDrift(room, category?.nom);
      }).toList();
    });
  }

  @override
  Future<RoomCategoryEntity?> getCategory({
    required String establishmentId,
    required String id,
  }) async {
    final row =
        await (_database.select(_database.roomCategories)..where(
              (c) =>
                  c.establishmentId.equals(establishmentId) &
                  c.id.equals(id) &
                  c.isDeleted.equals(false),
            ))
            .getSingleOrNull();
    return row == null ? null : _categoryFromDrift(row);
  }

  @override
  Future<RoomEntity?> getRoom({
    required String establishmentId,
    required String id,
  }) async {
    final query =
        _database.select(_database.rooms).join([
          leftOuterJoin(
            _database.roomCategories,
            _database.roomCategories.id.equalsExp(_database.rooms.categoryId) &
                _database.roomCategories.establishmentId.equals(
                  establishmentId,
                ) &
                _database.roomCategories.isDeleted.equals(false),
          ),
        ])..where(
          _database.rooms.establishmentId.equals(establishmentId) &
              _database.rooms.id.equals(id) &
              _database.rooms.isDeleted.equals(false),
        );

    final row = await query.getSingleOrNull();
    if (row == null) return null;
    return _roomFromDrift(
      row.readTable(_database.rooms),
      row.readTableOrNull(_database.roomCategories)?.nom,
    );
  }

  @override
  Future<RoomCategoryEntity> createCategory({
    required String establishmentId,
    required String name,
  }) async {
    final trimmedName = _requireName(name, 'catégorie');
    final order = await _maxCategoryOrder(establishmentId) + 1;
    final id = _uuid.v4();
    final now = DateTime.now();

    await _database
        .into(_database.roomCategories)
        .insert(
          RoomCategoriesCompanion.insert(
            id: id,
            establishmentId: Value(establishmentId),
            nom: trimmedName,
            ordre: Value(order),
            createdAt: now,
            updatedAt: now,
          ),
        );

    return RoomCategoryEntity(
      id: id,
      name: trimmedName,
      order: order,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<RoomCategoryEntity> updateCategory({
    required String establishmentId,
    required String id,
    required String name,
  }) async {
    final existing = await getCategory(
      establishmentId: establishmentId,
      id: id,
    );
    if (existing == null) throw StateError('Catégorie introuvable.');
    final trimmedName = _requireName(name, 'catégorie');
    final now = DateTime.now();

    await (_database.update(_database.roomCategories)..where(
          (c) => c.establishmentId.equals(establishmentId) & c.id.equals(id),
        ))
        .write(
          RoomCategoriesCompanion(
            nom: Value(trimmedName),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );

    return RoomCategoryEntity(
      id: id,
      name: trimmedName,
      order: existing.order,
      createdAt: existing.createdAt,
      updatedAt: now,
    );
  }

  @override
  Future<void> deleteCategory({
    required String establishmentId,
    required String id,
  }) async {
    final now = DateTime.now();
    await _database.transaction(() async {
      await (_database.update(_database.rooms)..where(
            (r) =>
                r.establishmentId.equals(establishmentId) &
                r.categoryId.equals(id),
          ))
          .write(
            RoomsCompanion(
              categoryId: const Value(null),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );

      await (_database.update(_database.roomCategories)..where(
            (c) => c.establishmentId.equals(establishmentId) & c.id.equals(id),
          ))
          .write(
            RoomCategoriesCompanion(
              isDeleted: const Value(true),
              updatedAt: Value(now),
              isDirty: const Value(true),
            ),
          );
    });
  }

  @override
  Future<RoomEntity> createRoom({
    required String establishmentId,
    String? categoryId,
    required String name,
    required RoomStatus status,
  }) async {
    final trimmedName = _requireName(name, 'chambre');
    final categoryName = await _resolveCategoryName(
      establishmentId,
      categoryId,
    );
    final id = _uuid.v4();
    final now = DateTime.now();

    await _database
        .into(_database.rooms)
        .insert(
          RoomsCompanion.insert(
            id: id,
            establishmentId: Value(establishmentId),
            categoryId: Value(categoryId),
            name: trimmedName,
            status: Value(status.storageValue),
            createdAt: now,
            updatedAt: now,
          ),
        );

    return RoomEntity(
      id: id,
      categoryId: categoryId,
      categoryName: categoryName,
      name: trimmedName,
      status: status,
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  Future<RoomEntity> updateRoom({
    required String establishmentId,
    required String id,
    String? categoryId,
    required String name,
    required RoomStatus status,
  }) async {
    final existing = await getRoom(establishmentId: establishmentId, id: id);
    if (existing == null) throw StateError('Chambre introuvable.');
    final trimmedName = _requireName(name, 'chambre');
    final categoryName = await _resolveCategoryName(
      establishmentId,
      categoryId,
    );
    final now = DateTime.now();

    await (_database.update(_database.rooms)..where(
          (r) => r.establishmentId.equals(establishmentId) & r.id.equals(id),
        ))
        .write(
          RoomsCompanion(
            categoryId: Value(categoryId),
            name: Value(trimmedName),
            status: Value(status.storageValue),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );

    return RoomEntity(
      id: id,
      categoryId: categoryId,
      categoryName: categoryName,
      name: trimmedName,
      status: status,
      createdAt: existing.createdAt,
      updatedAt: now,
    );
  }

  @override
  Future<void> deleteRoom({
    required String establishmentId,
    required String id,
  }) async {
    final now = DateTime.now();
    await (_database.update(_database.rooms)..where(
          (r) => r.establishmentId.equals(establishmentId) & r.id.equals(id),
        ))
        .write(
          RoomsCompanion(
            isDeleted: const Value(true),
            updatedAt: Value(now),
            isDirty: const Value(true),
          ),
        );
  }

  Future<int> _maxCategoryOrder(String establishmentId) async {
    final maxOrder = _database.roomCategories.ordre.max();
    final row =
        await (_database.selectOnly(_database.roomCategories)
              ..addColumns([maxOrder])
              ..where(
                _database.roomCategories.establishmentId.equals(
                      establishmentId,
                    ) &
                    _database.roomCategories.isDeleted.equals(false),
              ))
            .getSingle();
    return row.read(maxOrder) ?? 0;
  }

  Future<String?> _resolveCategoryName(
    String establishmentId,
    String? categoryId,
  ) async {
    if (categoryId == null) return null;
    final category = await getCategory(
      establishmentId: establishmentId,
      id: categoryId,
    );
    if (category == null) throw StateError('Catégorie introuvable.');
    return category.name;
  }

  String _requireName(String value, String label) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Le nom de la $label est obligatoire.');
    }
    return trimmed;
  }

  RoomCategoryEntity _categoryFromDrift(RoomCategory row) {
    return RoomCategoryEntity(
      id: row.id,
      name: row.nom,
      order: row.ordre,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }

  RoomEntity _roomFromDrift(Room row, String? categoryName) {
    return RoomEntity(
      id: row.id,
      categoryId: row.categoryId,
      categoryName: categoryName,
      name: row.name,
      status: RoomStatus.fromStorage(row.status),
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}
