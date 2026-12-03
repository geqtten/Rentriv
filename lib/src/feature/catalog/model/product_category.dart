import '../../../core/data/json.dart';

enum ProductFieldKind {
  text('Текст'),
  number('Число'),
  boolean('Да / нет');

  const ProductFieldKind(this.label);
  final String label;
}

final class ProductField {
  const ProductField({this.id, required this.label, required this.kind, this.required = false});

  factory ProductField.fromJson(Json json) => ProductField(
    id: json['id'] as String,
    label: json['label'] as String,
    kind: ProductFieldKind.values.byName(json['kind'] as String),
    required: json['required'] as bool,
  );

  final String? id;
  final String label;
  final ProductFieldKind kind;
  final bool required;

  Json toJson() => {'id': ?id, 'label': label, 'kind': kind.name, 'required': required};
}

final class ProductCategory {
  ProductCategory({this.id, required this.name, Iterable<ProductField> fields = const []})
    : fields = List.unmodifiable(fields);

  factory ProductCategory.fromJson(Json json) => ProductCategory(
    id: json['id'] as String,
    name: json['name'] as String,
    fields: rows(json['fields']).map(ProductField.fromJson),
  );

  final String? id;
  final String name;
  final List<ProductField> fields;

  Json toJson() => {'name': name, 'fields': fields.map((field) => field.toJson()).toList()};
}
