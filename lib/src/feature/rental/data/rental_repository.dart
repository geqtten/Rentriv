import '../../inspection/model/inspection.dart';
import '../model/rental.dart';
import 'rental_data_source.dart';

abstract interface class RentalRepository {
  Future<String> createOrderReturn(OrderReturnRequest request, String key);
  Future<Rental> get(String id);
  Future<Rental> create(RentalRequest input, String key);
  Future<String> startInspection({
    required String rentalId,
    required String itemId,
    required InspectionKind kind,
    required String key,
  });
  Future<List<RentalOperation>> operations({
    required String point,
    required String query,
    required InspectionKind? kind,
    required int offset,
  });
}

final class RentalRepositoryImpl implements RentalRepository {
  const RentalRepositoryImpl(this._source);
  final RentalDataSource _source;

  @override
  Future<String> createOrderReturn(OrderReturnRequest request, String key) =>
      _source.createOrderReturn(request, key);

  @override
  Future<Rental> get(String id) => _source.get(id);

  @override
  Future<Rental> create(RentalRequest input, String key) => _source.create(input, key);

  @override
  Future<String> startInspection({
    required String rentalId,
    required String itemId,
    required InspectionKind kind,
    required String key,
  }) => _source.startInspection(
    rentalId: rentalId,
    itemId: itemId,
    kind: kind,
    key: key,
  );

  @override
  Future<List<RentalOperation>> operations({
    required String point,
    required String query,
    required InspectionKind? kind,
    required int offset,
  }) => _source.operations(
    point: point,
    query: query,
    kind: kind,
    offset: offset,
  );
}
