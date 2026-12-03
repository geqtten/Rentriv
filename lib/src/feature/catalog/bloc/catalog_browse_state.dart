import '../model/equipment.dart';

sealed class CatalogBrowseState {
  CatalogBrowseState(Iterable<Equipment> items) : items = List.unmodifiable(items);
  final List<Equipment> items;
}

final class CatalogBrowseLoading extends CatalogBrowseState {
  CatalogBrowseLoading(super.items);
}

final class CatalogBrowseReady extends CatalogBrowseState {
  CatalogBrowseReady(super.items, {required this.hasMore});
  final bool hasMore;
}

final class CatalogBrowseFailed extends CatalogBrowseState {
  CatalogBrowseFailed(super.items, this.error);
  final Object error;
}
