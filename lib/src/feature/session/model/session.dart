import '../../../core/data/json.dart';

enum SignInAction { login, register, acceptInvitation, demo }

final class Session {
  const Session({
    required this.userId,
    required this.accessToken,
    required this.refreshToken,
    this.organizationId,
  });

  factory Session.fromJson(Json json) => Session(
    userId: json['user_id'] as String,
    accessToken: json['access'] as String,
    refreshToken: json['refresh'] as String,
    organizationId: json['organization'] as String?,
  );

  final String userId;
  final String accessToken;
  final String refreshToken;
  final String? organizationId;

  Session withOrganization(String id) => Session(
    userId: userId,
    accessToken: accessToken,
    refreshToken: refreshToken,
    organizationId: id,
  );

  Json toJson() => {
    'user_id': userId,
    'access': accessToken,
    'refresh': refreshToken,
    'organization': organizationId,
  };
}

final class SignInForm {
  const SignInForm({
    required this.action,
    this.role,
    this.email,
    this.password,
    this.name,
    this.organization,
    this.invitationToken,
    this.remember = true,
  });

  final SignInAction action;
  final String? role;
  final String? email;
  final String? password;
  final String? name;
  final String? organization;
  final String? invitationToken;
  final bool remember;
}

typedef SignInOptions = ({bool demo, bool recovery});
