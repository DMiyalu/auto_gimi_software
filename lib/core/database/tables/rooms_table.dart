import 'package:drift/drift.dart';

import 'room_categories_table.dart';

class Rooms extends Table {
  TextColumn get id => text()();
  TextColumn get establishmentId => text().withDefault(const Constant(''))();
  TextColumn get categoryId =>
      text().nullable().references(RoomCategories, #id)();
  TextColumn get name => text()();
  TextColumn get status => text().withDefault(const Constant('libre'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  BoolColumn get isDirty => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
