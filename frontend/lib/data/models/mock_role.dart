enum MockRole { admin, contributor, user }

extension MockRolePermissions on MockRole {
  bool get canModerate => this == MockRole.admin;
  bool get canAdminister => this == MockRole.admin;
  bool get canManageInstitutes => this == MockRole.admin;
  bool get canManageContributors => this == MockRole.admin;
  bool get canManageAcademicData =>
      this == MockRole.admin || this == MockRole.contributor;

  bool get isAdmin => this == MockRole.admin;
  bool get isContributor => this == MockRole.contributor;
  bool get isUser => this == MockRole.user;
}
