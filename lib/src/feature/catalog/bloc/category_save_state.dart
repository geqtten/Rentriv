import '../model/product_category.dart';

sealed class CategorySaveState {
  const CategorySaveState();
}

final class CategorySaveIdle extends CategorySaveState {
  const CategorySaveIdle();
}

final class CategorySaving extends CategorySaveState {
  const CategorySaving();
}

final class CategorySaved extends CategorySaveState {
  const CategorySaved(this.category);
  final ProductCategory category;
}

final class CategorySaveFailed extends CategorySaveState {
  const CategorySaveFailed(this.error);
  final Object error;
}
