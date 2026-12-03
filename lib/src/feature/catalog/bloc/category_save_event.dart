import '../model/product_category.dart';

sealed class CategorySaveEvent {
  const CategorySaveEvent();
}

final class CategorySubmitted extends CategorySaveEvent {
  const CategorySubmitted(this.category);
  final ProductCategory category;
}
