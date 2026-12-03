import 'dart:convert';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';

import '../../../core/logic/bloc_transformer.dart';
import '../data/catalog_repository.dart';
import 'category_save_event.dart';
import 'category_save_state.dart';

export 'category_save_event.dart';
export 'category_save_state.dart';

final class CategorySaveBloc extends Bloc<CategorySaveEvent, CategorySaveState> {
  CategorySaveBloc({required this._repository}) : super(const CategorySaveIdle()) {
    on<CategorySubmitted>(_onSubmitted, transformer: sequential());
  }

  final CatalogRepository _repository;
  String? _payload;
  String? _requestKey;

  Future<void> _onSubmitted(CategorySubmitted event, Emitter<CategorySaveState> emit) async {
    if (state is CategorySaved) return;
    final payload = jsonEncode(event.category.toJson());
    if (_payload != payload) {
      _payload = payload;
      _requestKey = const Uuid().v4();
    }
    emit(const CategorySaving());
    try {
      emit(CategorySaved(await _repository.saveCategory(event.category, _requestKey!)));
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(CategorySaveFailed(error));
    }
  }
}
