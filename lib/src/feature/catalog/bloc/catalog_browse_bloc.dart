import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/data/api.dart';
import '../../../core/logic/bloc_transformer.dart';
import '../data/catalog_data_source.dart' show catalogPageSize;
import '../data/catalog_repository.dart';
import '../model/equipment.dart';
import 'catalog_browse_event.dart';
import 'catalog_browse_state.dart';

export 'catalog_browse_event.dart';
export 'catalog_browse_state.dart';

final class CatalogBrowseBloc extends Bloc<CatalogBrowseEvent, CatalogBrowseState> {
  CatalogBrowseBloc({required this._repository}) : super(CatalogBrowseLoading(const [])) {
    on<CatalogBrowseRequested>(_onRequested);
    on<CatalogNextPageRequested>(_onNextPage, transformer: sequential());
  }

  final CatalogRepository _repository;
  CatalogBrowseRequested? _request;

  Future<void> _onRequested(CatalogBrowseRequested event, Emitter<CatalogBrowseState> emit) async {
    _request = event;
    final cached = event.cached.where(
      (item) =>
          item.matches(event.query.toLowerCase()) &&
          (event.categoryId == null || item.categoryId == event.categoryId) &&
          (event.status == null || item.status == event.status),
    );
    await _load(event, const [], cached, emit);
  }

  Future<void> _onNextPage(CatalogNextPageRequested event, Emitter<CatalogBrowseState> emit) async {
    final request = _request;
    if (state case CatalogBrowseReady(:final items, hasMore: true) when request != null) {
      await _load(request, items, items, emit);
    }
  }

  Future<void> _load(
    CatalogBrowseRequested request,
    List<Equipment> previous,
    Iterable<Equipment> cached,
    Emitter<CatalogBrowseState> emit,
  ) async {
    emit(CatalogBrowseLoading(cached));
    try {
      final result = await _repository.search(
        query: request.query,
        point: request.point,
        offset: previous.length,
        categoryId: request.categoryId,
        status: request.status,
      );
      if (!identical(_request, request)) return;
      emit(CatalogBrowseReady([...previous, ...result], hasMore: result.length == catalogPageSize));
    } on Object catch (error, stackTrace) {
      if (!identical(_request, request)) return;
      addError(error, stackTrace);
      final forbidden = error is ApiFailure && (error.status == 401 || error.status == 403);
      emit(CatalogBrowseFailed(forbidden ? const [] : cached, error));
    }
  }
}
