class AdminIdentity {
  final String id, role;
  final Set<String> permissions;
  const AdminIdentity({
    required this.id,
    required this.role,
    required this.permissions,
  });
  factory AdminIdentity.fromJson(Map<String, dynamic> json) {
    final role = json['role'] as String;
    if (!['ADMIN', 'SUPER_ADMIN'].contains(role)) {
      throw const FormatException('Invalid administrative role');
    }
    return AdminIdentity(
      id: json['id'] as String,
      role: role,
      permissions: (json['permissions'] as List).cast<String>().toSet(),
    );
  }
  bool can(String permission) => permissions.contains(permission);
  bool canManage(AdminUser user) =>
      id != user.id &&
      can('users:manage') &&
      (role == 'SUPER_ADMIN' || user.role == 'USER');
  String get fingerprint =>
      '$id:$role:${(permissions.toList()..sort()).join(',')}';
}

class AdminPage<T> {
  final List<T> items;
  final int total, page, limit, totalPages;
  const AdminPage({
    required this.items,
    required this.total,
    required this.page,
    required this.limit,
    required this.totalPages,
  });
  factory AdminPage.fromJson(
    Map<String, dynamic> json,
    T Function(Map<String, dynamic>) parse,
  ) {
    final meta = json['meta'] as Map<String, dynamic>;
    return AdminPage(
      items: (json['data'] as List)
          .map((item) => parse(item as Map<String, dynamic>))
          .toList(),
      total: meta['total'] as int,
      page: meta['page'] as int,
      limit: meta['limit'] as int,
      totalPages: meta['totalPages'] as int,
    );
  }
}

class AdminUser {
  final String id, name, email, role, status;
  final bool verified, mfa;
  final DateTime createdAt;
  final DateTime? updatedAt;
  const AdminUser({
    required this.id,
    required this.name,
    required this.email,
    required this.role,
    required this.status,
    required this.verified,
    required this.mfa,
    required this.createdAt,
    this.updatedAt,
  });
  factory AdminUser.fromJson(Map<String, dynamic> json) => AdminUser(
    id: json['id'] as String,
    name: json['fullName'] as String,
    email: json['email'] as String,
    role: json['role'] as String,
    status: json['status'] as String,
    verified: json['emailVerified'] as bool,
    mfa: json['twoFactorEnabled'] as bool,
    createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
    updatedAt: json['updatedAt'] == null
        ? null
        : DateTime.parse(json['updatedAt'] as String).toUtc(),
  );
}

class AdminAuditEntry {
  final String id, action, actorId, actorRole, targetType, targetId, reason;
  final DateTime createdAt;
  final Map<String, dynamic>? before, after;
  const AdminAuditEntry({
    required this.id,
    required this.action,
    required this.actorId,
    required this.actorRole,
    required this.targetType,
    required this.targetId,
    required this.reason,
    required this.createdAt,
    this.before,
    this.after,
  });
  factory AdminAuditEntry.fromJson(Map<String, dynamic> json) =>
      AdminAuditEntry(
        id: json['id'] as String,
        action: json['action'] as String,
        actorId: json['actorId'] as String,
        actorRole: json['actorRole'] as String,
        targetType: json['targetType'] as String,
        targetId: json['targetId'] as String,
        reason: json['reason'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
        before: json['before'] as Map<String, dynamic>?,
        after: json['after'] as Map<String, dynamic>?,
      );
}

Map<String, int> _counts(Map<String, dynamic> json) => json.map((key, value) {
  if (value is! num ||
      !value.isFinite ||
      value < 0 ||
      value != value.truncate()) {
    throw const FormatException('Invalid counter');
  }
  return MapEntry(key, value.toInt());
});

class AdminOperations {
  final DateTime generatedAt;
  final int days;
  final Map<String, int> summary, deliveries;
  final List<AdminActivityPoint> series;
  const AdminOperations({
    required this.generatedAt,
    required this.days,
    required this.summary,
    required this.deliveries,
    required this.series,
  });
  factory AdminOperations.fromJson(Map<String, dynamic> json) =>
      AdminOperations(
        generatedAt: DateTime.parse(json['generatedAt'] as String).toLocal(),
        days: json['days'] as int,
        summary: _counts(json['summary'] as Map<String, dynamic>),
        deliveries: _counts(json['deliveries'] as Map<String, dynamic>),
        series: (json['series'] as List)
            .map(
              (item) =>
                  AdminActivityPoint.fromJson(item as Map<String, dynamic>),
            )
            .toList(),
      );
}

class AdminActivityPoint {
  final DateTime day;
  final int newUsers, actions;
  const AdminActivityPoint({
    required this.day,
    required this.newUsers,
    required this.actions,
  });
  factory AdminActivityPoint.fromJson(Map<String, dynamic> json) =>
      AdminActivityPoint(
        day: DateTime.parse(json['day'] as String),
        newUsers: json['newUsers'] as int,
        actions: json['adminActions'] as int,
      );
}

class AdminRate {
  final String id, from, to;
  final double rate;
  final DateTime effectiveDate;
  final DateTime? updatedAt;
  const AdminRate({
    required this.id,
    required this.from,
    required this.to,
    required this.rate,
    required this.effectiveDate,
    this.updatedAt,
  });
  factory AdminRate.fromJson(Map<String, dynamic> json) => AdminRate(
    id: json['id'] as String,
    from: json['fromCurrency'] as String,
    to: json['toCurrency'] as String,
    rate: (json['rate'] as num).toDouble(),
    effectiveDate: DateTime.parse(json['effectiveDate'] as String),
    updatedAt: json['updatedAt'] == null
        ? null
        : DateTime.parse(json['updatedAt'] as String).toUtc(),
  );
}
