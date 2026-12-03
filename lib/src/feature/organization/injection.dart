import '../../core/data/api.dart';
import 'data/organization_data_source.dart';
import 'data/organization_repository.dart';

final class OrganizationContainer {
  OrganizationContainer.create(Api api)
    : repository = OrganizationRepositoryImpl(OrganizationDataSourceImpl(api));

  final OrganizationRepository repository;
}
