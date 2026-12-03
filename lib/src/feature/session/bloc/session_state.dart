import '../model/session.dart';

sealed class SessionState {
  const SessionState({this.session});

  const factory SessionState.idle() = SessionIdle;
  const factory SessionState.processing({Session? session}) = SessionProcessing;
  const factory SessionState.success({required Session? session}) = SessionSuccess;
  const factory SessionState.failure({
    required Object error,
    Session? session,
  }) = SessionFailure;

  final Session? session;
  bool get signedIn => session != null;
  bool get loading => this is SessionIdle || this is SessionProcessing;
  String? get error => switch (this) {
    SessionFailure(:final cause) => cause.toString(),
    _ => null,
  };
}

final class SessionIdle extends SessionState {
  const SessionIdle();
}

final class SessionProcessing extends SessionState {
  const SessionProcessing({super.session});
}

final class SessionSuccess extends SessionState {
  const SessionSuccess({required super.session});
}

final class SessionFailure extends SessionState {
  const SessionFailure({required Object error, super.session}) : cause = error;
  final Object cause;
}
