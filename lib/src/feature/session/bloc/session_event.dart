import '../model/session.dart';

sealed class SessionEvent {
  const SessionEvent();
}

final class SessionRequested extends SessionEvent {
  const SessionRequested();
}

final class SessionSignInRequested extends SessionEvent {
  const SessionSignInRequested(this.form);
  final SignInForm form;
}

final class SessionLoggedOut extends SessionEvent {
  const SessionLoggedOut();
}

final class SessionExpired extends SessionEvent {
  const SessionExpired();
}

final class SessionErrorDismissed extends SessionEvent {
  const SessionErrorDismissed();
}
