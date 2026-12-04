import 'dart:convert';
import 'dart:typed_data';

import '../../../core/data/api.dart';
import '../../../core/data/json.dart';
import '../model/equipment.dart';
import '../model/equipment_defect.dart';
import '../model/product_category.dart';

const catalogPageSize = 50;

abstract interface class CatalogDataSource {
  Future<List<Equipment>> search({
    required String query,
    required String point,
    required int offset,
    String? categoryId,
    EquipmentStatus? status,
  });
  Future<ProductCategory> saveCategory(ProductCategory category, String key);
  Future<Equipment> equipment(String id);
  Future<Equipment> resolveQr(String token);
  Future<Uint8List> cover(String id);
  Future<Equipment> create(EquipmentInput input, String key);
  Future<Equipment> update(String id, EquipmentInput input);
  Future<void> putCover(String id, Uint8List photo);
  Future<void> changeCondition(String id, EquipmentStatus condition);
  Future<List<EquipmentDefect>> defects(String id, int offset);
  Future<void> addDefect(
    String id,
    String description,
    String angle,
    List<Uint8List> photos,
    String key,
  );
  Future<void> updateRepair(String id, String defectId, RepairStatus status);
  Future<Uint8List> defectPhoto(String id, String defectId, int index);
  Future<EquipmentPhotoSuggestion> suggestEquipment(Uint8List photo);
  Future<String> suggestDefect(Uint8List photo);
}

final class CatalogDataSourceImpl implements CatalogDataSource {
  const CatalogDataSourceImpl(this._api);
  final Api _api;

  @override
  Future<List<Equipment>> search({
    required String query,
    required String point,
    required int offset,
    String? categoryId,
    EquipmentStatus? status,
  }) async {
    final path = Uri(
      path: '/equipment',
      queryParameters: {
        'q': query,
        'location': point,
        'offset': '$offset',
        'limit': '$catalogPageSize',
        'category': ?categoryId,
        'status': ?status?.name,
      },
    ).toString();
    return rows(await _api.json(path)).map(Equipment.fromJson).toList(growable: false);
  }

  @override
  Future<ProductCategory> saveCategory(ProductCategory category, String key) async {
    final id = category.id;
    final result = await _api.json(
      id == null ? '/categories' : '/categories/$id',
      method: id == null ? 'POST' : 'PATCH',
      body: category.toJson(),
      key: key,
    );
    return ProductCategory.fromJson(object(result));
  }

  @override
  Future<Equipment> equipment(String id) => _get('/equipment/$id');

  @override
  Future<Equipment> resolveQr(String token) => _get('/qr/${Uri.encodeComponent(token)}');

  @override
  Future<Uint8List> cover(String id) => _api.bytes('/equipment/$id/cover');

  @override
  Future<Equipment> create(EquipmentInput input, String key) async => Equipment.fromJson(
    object(
      await _api.json(
        '/equipment',
        method: 'POST',
        body: input.toJson(),
        key: key,
      ),
    ),
  );

  @override
  Future<Equipment> update(String id, EquipmentInput input) async => Equipment.fromJson(
    object(
      await _api.json(
        '/equipment/$id',
        method: 'PATCH',
        body: input.toJson(),
      ),
    ),
  );

  @override
  Future<void> putCover(String id, Uint8List photo) async {
    await _api.json(
      '/equipment/$id/cover',
      method: 'POST',
      body: {'data': base64Encode(photo)},
    );
  }

  @override
  Future<void> changeCondition(String id, EquipmentStatus condition) async {
    await _api.json(
      '/equipment/$id',
      method: 'PATCH',
      body: {'condition': condition.name},
    );
  }

  Future<Equipment> _get(String path) async => Equipment.fromJson(object(await _api.json(path)));

  @override
  Future<List<EquipmentDefect>> defects(String id, int offset) async =>
      rows(await _api.json('/equipment/$id/defects?offset=$offset'))
          .map(EquipmentDefect.fromJson)
          .toList(growable: false);

  @override
  Future<void> addDefect(
    String id,
    String description,
    String angle,
    List<Uint8List> photos,
    String key,
  ) async {
    await _api.json(
      '/equipment/$id/defects',
      method: 'POST',
      key: key,
      body: {
        'description': description,
        'angle': angle,
        'photos': photos.map(base64Encode).toList(),
      },
    );
  }

  @override
  Future<void> updateRepair(String id, String defectId, RepairStatus status) async {
    await _api.json(
      '/equipment/$id/defects/$defectId',
      method: 'PATCH',
      body: {'status': status.value},
    );
  }

  @override
  Future<Uint8List> defectPhoto(String id, String defectId, int index) =>
      _api.bytes('/equipment/$id/defects/$defectId/photos/$index');

  @override
  Future<EquipmentPhotoSuggestion> suggestEquipment(Uint8List photo) async =>
      EquipmentPhotoSuggestion.fromJson(
        object(
          await _api.json(
            '/equipment-photo-suggestion',
            method: 'POST',
            body: {'data': base64Encode(photo)},
          ),
        ),
      );

  @override
  Future<String> suggestDefect(Uint8List photo) async =>
      object(
            await _api.json(
              '/defect-photo-suggestion',
              method: 'POST',
              body: {'data': base64Encode(photo)},
            ),
          )['description']
          as String;
}
