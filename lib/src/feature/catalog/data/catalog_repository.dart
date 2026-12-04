import 'dart:typed_data';

import '../../../core/data/api.dart';
import '../model/equipment.dart';
import '../model/equipment_defect.dart';
import '../model/product_category.dart';
import 'catalog_data_source.dart';

abstract interface class CatalogRepository {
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
  Future<Equipment> resolveManualCode(String value);
  Future<Uint8List> cover(String id);
  Future<Equipment> save(
    EquipmentInput input, {
    required String requestKey,
    String? id,
  });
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

final class CatalogRepositoryImpl implements CatalogRepository {
  const CatalogRepositoryImpl(this._source);
  final CatalogDataSource _source;

  @override
  Future<List<Equipment>> search({
    required String query,
    required String point,
    required int offset,
    String? categoryId,
    EquipmentStatus? status,
  }) => _source.search(
    query: query,
    point: point,
    offset: offset,
    categoryId: categoryId,
    status: status,
  );

  @override
  Future<ProductCategory> saveCategory(ProductCategory category, String key) =>
      _source.saveCategory(category, key);

  @override
  Future<Equipment> equipment(String id) => _source.equipment(id);

  @override
  Future<Equipment> resolveQr(String value) => _source.resolveQr(value.trim().split('/').last);

  @override
  Future<Equipment> resolveManualCode(String value) async {
    final code = value.trim();
    try {
      return await resolveQr(code);
    } on ApiFailure catch (failure) {
      if (failure.status != 404) rethrow;
    }

    final inventoryNumber = code.toLowerCase();
    for (var offset = 0; ; offset += catalogPageSize) {
      final page = await search(query: code, point: '', offset: offset);
      final match = page
          .where((item) => item.inventoryNumber.toLowerCase() == inventoryNumber)
          .firstOrNull;
      if (match != null) return match;
      if (page.length < catalogPageSize) {
        throw const ApiFailure(
          'Оборудование с таким QR-кодом или инвентарным номером не найдено.',
          404,
        );
      }
    }
  }

  @override
  Future<Uint8List> cover(String id) => _source.cover(id);

  @override
  Future<Equipment> save(
    EquipmentInput input, {
    required String requestKey,
    String? id,
  }) => id == null ? _source.create(input, requestKey) : _source.update(id, input);

  @override
  Future<void> putCover(String id, Uint8List photo) => _source.putCover(id, photo);

  @override
  Future<void> changeCondition(String id, EquipmentStatus condition) =>
      _source.changeCondition(id, condition);

  @override
  Future<List<EquipmentDefect>> defects(String id, int offset) => _source.defects(id, offset);

  @override
  Future<void> addDefect(
    String id,
    String description,
    String angle,
    List<Uint8List> photos,
    String key,
  ) => _source.addDefect(id, description, angle, photos, key);

  @override
  Future<void> updateRepair(String id, String defectId, RepairStatus status) =>
      _source.updateRepair(id, defectId, status);

  @override
  Future<Uint8List> defectPhoto(String id, String defectId, int index) =>
      _source.defectPhoto(id, defectId, index);

  @override
  Future<EquipmentPhotoSuggestion> suggestEquipment(Uint8List photo) =>
      _source.suggestEquipment(photo);

  @override
  Future<String> suggestDefect(Uint8List photo) => _source.suggestDefect(photo);
}
