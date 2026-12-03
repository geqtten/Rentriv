import '../../core/data/api.dart';
import 'data/catalog_data_source.dart';
import 'data/catalog_repository.dart';

final class CatalogContainer {
  CatalogContainer.create(Api api) : repository = CatalogRepositoryImpl(CatalogDataSourceImpl(api));

  final CatalogRepository repository;
}
