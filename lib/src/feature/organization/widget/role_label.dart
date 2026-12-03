import '../model/organization.dart';

String roleLabel(OrganizationRole role) => switch (role) {
  OrganizationRole.owner => 'Владелец',
  OrganizationRole.manager => 'Менеджер',
  OrganizationRole.operator => 'Сотрудник',
};
