enum RoomStatus {
  free,
  occupied,
  reserved;

  String get storageValue => switch (this) {
    free => 'libre',
    occupied => 'occupee',
    reserved => 'reservee',
  };

  String get label => switch (this) {
    free => 'Libre',
    occupied => 'Occupée',
    reserved => 'Réservée',
  };

  static RoomStatus fromStorage(String? value) {
    return RoomStatus.values.firstWhere(
      (status) => status.storageValue == value,
      orElse: () => RoomStatus.free,
    );
  }
}

class RoomEntity {
  const RoomEntity({
    required this.id,
    this.categoryId,
    this.categoryName,
    required this.name,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String? categoryId;
  final String? categoryName;
  final String name;
  final RoomStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
}
