double groupAmount(dynamic value) => num.tryParse('$value')?.toDouble() ?? 0;

List<Map<String, dynamic>> groupRows(dynamic value) => (value as List? ?? [])
    .map((row) => Map<String, dynamic>.from(row as Map))
    .toList();

class GroupModel {
  final String id;
  final String name;
  final String currency;
  final String ownerId;

  GroupModel.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      currency = json['currency'] as String,
      ownerId = json['ownerId'] as String;
}

class GroupMember {
  final String id;
  final String? userId;
  final String name;
  final String role;
  final double balance;
  final bool active;

  GroupMember.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      userId = json['userId'] as String?,
      name = json['name'] as String,
      role = json['role'] as String,
      balance = groupAmount(json['balance']),
      active = json['removedAt'] == null && json['userId'] != null;
}

class GroupDetail extends GroupModel {
  final List<GroupMember> members;
  final List<Map<String, dynamic>> wallets;
  final List<Map<String, dynamic>> budgets;
  final List<Map<String, dynamic>> expenses;
  final List<Map<String, dynamic>> settlements;
  final List<Map<String, dynamic>> suggestions;
  final List<Map<String, dynamic>> activities;

  GroupDetail.fromJson(super.json)
    : members = groupRows(json['members']).map(GroupMember.fromJson).toList(),
      wallets = groupRows(json['wallets']),
      budgets = groupRows(json['budgets']),
      expenses = groupRows(json['expenses']),
      settlements = groupRows(json['settlements']),
      suggestions = groupRows(json['suggestions']),
      activities = groupRows(json['activities']),
      super.fromJson();

  GroupMember member(String id) =>
      members.firstWhere((member) => member.id == id);
  GroupMember me(String userId) =>
      members.firstWhere((member) => member.userId == userId && member.active);
}
