import '../model/equipment.dart';

sealed class CatalogBrowseEvent {
  const CatalogBrowseEvent();
}

final class CatalogBrowseRequested extends CatalogBrowseEvent {
  CatalogBrowseRequested({
    required this.query,
    required this.point,
    required Iterable<Equipment> cached,
    this.categoryId,
    this.status,
  }) : cached = List.unmodifiable(cached);

  final String query, point;
  final List<Equipment> cached;
  final String? categoryId;
  final EquipmentStatus? status;
}

final class CatalogNextPageRequested extends CatalogBrowseEvent {
  const CatalogNextPageRequested();
}
