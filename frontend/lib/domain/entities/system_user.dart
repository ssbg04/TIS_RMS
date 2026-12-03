class SystemUser {
  final int id;
  final String username;
  final String firstName;
  final String? middleName;
  final String lastName;
  final String? extension;
  final String role;
  final String? email;
  final String? phone;
  final bool isActive;
  final String? createdAt;
  final String? addedByUsername;
  final String? addedByName;
  final bool twoFactorEnabled;
  final String? twoFactorMethod;
  final String? lastLoginAt;
  final String? avatarUrl;

  SystemUser({
    required this.id,
    required this.username,
    required this.firstName,
    this.middleName,
    required this.lastName,
    this.extension,
    required this.role,
    this.email,
    this.phone,
    this.isActive = true,
    this.createdAt,
    this.addedByUsername,
    this.addedByName,
    this.twoFactorEnabled = false,
    this.twoFactorMethod,
    this.lastLoginAt,
    this.avatarUrl,
  });

  String get fullName {
    final mid = middleName != null && middleName!.isNotEmpty
        ? '${middleName![0]}. '
        : '';
    final ext = extension != null && extension!.isNotEmpty ? ' $extension' : '';
    return '$firstName $mid$lastName$ext'.trim();
  }

  String get initials {
    final f = firstName.isNotEmpty ? firstName[0] : '';
    final l = lastName.isNotEmpty ? lastName[0] : '';
    return '$f$l'.toUpperCase();
  }

  factory SystemUser.fromJson(Map<String, dynamic> json) {
    return SystemUser(
      id: json['id'] as int,
      username: json['username'] as String,
      firstName: json['first_name'] as String,
      middleName: json['middle_name'] as String?,
      lastName: json['last_name'] as String,
      extension: json['extension'] as String?,
      role: json['role'] as String,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      isActive: (json['is_active'] as int? ?? 1) == 1,
      createdAt: json['created_at'] as String?,
      addedByUsername: json['added_by_username'] as String?,
      addedByName: json['added_by_name'] as String?,
      twoFactorEnabled: json['two_factor_enabled'] == 1 ||
          json['two_factor_enabled'] == true,
      twoFactorMethod: json['two_factor_method'] as String?,
      lastLoginAt: json['last_login_at'] as String?,
      avatarUrl: (json['avatar_url'] ?? json['avatarUrl']) as String?,
    );
  }

  SystemUser copyWith({
    int? id,
    String? username,
    String? firstName,
    String? middleName,
    String? lastName,
    String? extension,
    String? role,
    String? email,
    String? phone,
    bool? isActive,
    String? createdAt,
    String? addedByUsername,
    String? addedByName,
    bool? twoFactorEnabled,
    String? twoFactorMethod,
    String? lastLoginAt,
    String? avatarUrl,
    bool clearAvatar = false,
  }) {
    return SystemUser(
      id: id ?? this.id,
      username: username ?? this.username,
      firstName: firstName ?? this.firstName,
      middleName: middleName ?? this.middleName,
      lastName: lastName ?? this.lastName,
      extension: extension ?? this.extension,
      role: role ?? this.role,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      addedByUsername: addedByUsername ?? this.addedByUsername,
      addedByName: addedByName ?? this.addedByName,
      twoFactorEnabled: twoFactorEnabled ?? this.twoFactorEnabled,
      twoFactorMethod: twoFactorMethod ?? this.twoFactorMethod,
      lastLoginAt: lastLoginAt ?? this.lastLoginAt,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
    );
  }
}
