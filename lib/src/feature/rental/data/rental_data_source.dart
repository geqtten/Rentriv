import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../../inspection/model/inspection.dart';
import '../model/rental.dart';

abstract interface class RentalDataSource {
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

final class RentalDataSourceImpl implements RentalDataSource {
  const RentalDataSourceImpl(this._api);
  final Api _api;

  @override
  Future<String> createOrderReturn(OrderReturnRequest request, String key) async {
    final result = object(
      await _api.json(
        '/order-returns',
        method: 'POST',
        key: key,
        body: {
          'order_ref': request.reference,
          'equipment_id': request.equipmentId,
          'quantity': request.quantity,
        },
      ),
    );
    return result['id'] as String;
  }

  @override
  Future<Rental> get(String id) async => Rental.fromJson(object(await _api.json('/rentals/$id')));

  @override
  Future<Rental> create(RentalRequest input, String key) async => Rental.fromJson(
    object(
      await _api.json(
        '/rentals',
        method: 'POST',
        key: key,
        body: {
          'equipment_ids': input.equipmentIds,
          'external_ref': input.contract,
          'customer_ref': input.customer,
          if (input.due case final date?)
            'expected_return_at': date.toIso8601String().substring(0, 10),
        },
      ),
    ),
  );

  @override
  Future<String> startInspection({
    required String rentalId,
    required String itemId,
    required InspectionKind kind,
    required String key,
  }) async {
    final row = object(
      await _api.json(
        '/rentals/$rentalId/items/$itemId/inspections',
        method: 'POST',
        key: key,
        body: {'kind': kind.value},
      ),
    );
    return row['id'] as String;
  }

  @override
  Future<List<RentalOperation>> operations({
    required String point,
    required String query,
    required InspectionKind? kind,
    required int offset,
  }) async {
    final path = Uri(
      path: '/operations',
      queryParameters: {
        'location': point,
        'q': query,
        'offset': '$offset',
        if (kind != null) 'kind': kind.value,
      },
    ).toString();
    return rows(await _api.json(path)).map(RentalOperation.fromJson).toList(growable: false);
  }
}
