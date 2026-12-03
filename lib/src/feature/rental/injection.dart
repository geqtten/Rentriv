import '../../core/data/api.dart';
import 'data/rental_data_source.dart';
import 'data/rental_repository.dart';

final class RentalContainer {
  RentalContainer.create(Api api) : repository = RentalRepositoryImpl(RentalDataSourceImpl(api));

  final RentalRepository repository;
}
