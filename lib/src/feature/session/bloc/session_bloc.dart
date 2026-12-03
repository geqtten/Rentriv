import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/logic/bloc_transformer.dart';
import '../data/session_repository.dart';
import 'session_event.dart';
import 'session_state.dart';

export 'session_event.dart';
export 'session_state.dart';

final class SessionBloc extends Bloc<SessionEvent, SessionState> {
  SessionBloc({required this._repository}) : super(const SessionState.idle()) {
    on<SessionEvent>(_handle, transformer: sequential());
  }

  final SessionRepository _repository;

  Future<void> _handle(SessionEvent event, Emitter<SessionState> emit) async {
    try {
      switch (event) {
        case SessionRequested():
          emit(const SessionState.processing());
          final session = await _repository.restore();
          emit(SessionState.success(session: session));
        case SessionSignInRequested(:final form):
          if (state.signedIn) return;
          emit(const SessionState.processing());
          final session = await _repository.signIn(form);
          emit(SessionState.success(session: session));
        case SessionLoggedOut():
          emit(SessionState.processing(session: state.session));
          await _repository.signOut();
          emit(const SessionState.success(session: null));
        case SessionExpired():
          if (!state.signedIn ||
              _repository.session != null && state.session?.userId != _repository.session?.userId) {
            return;
          }
          await _repository.clear();
          emit(
            const SessionState.failure(
              error: 'Войдите снова, чтобы открыть рабочее пространство.',
            ),
          );
        case SessionErrorDismissed():
          if (state is SessionFailure) {
            emit(SessionState.success(session: state.session));
          }
      }
    } on Object catch (error, stackTrace) {
      addError(error, stackTrace);
      emit(SessionState.failure(error: error, session: _repository.session));
    }
  }
}
