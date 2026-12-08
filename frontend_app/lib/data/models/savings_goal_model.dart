class SavingsContribution {
  final String id;
  final double amount;
  final DateTime date;
  final String walletName;
  final String? note;

  SavingsContribution.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      amount = (json['amount'] as num).toDouble(),
      date = DateTime.parse(json['contributionDate'] as String),
      walletName = json['wallet']?['name'] as String? ?? '',
      note = json['note'] as String?;
}

class SavingsGoal {
  final String id;
  final String name;
  final String currency;
  final String status;
  final double target;
  final double current;
  final double opening;
  final DateTime? targetDate;
  final List<SavingsContribution> contributions;

  SavingsGoal.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      currency = json['currency'] as String? ?? 'VND',
      status = json['status'] as String,
      target = (json['targetAmount'] as num).toDouble(),
      current = (json['currentAmount'] as num).toDouble(),
      opening = (json['openingAmount'] as num?)?.toDouble() ?? 0,
      targetDate = DateTime.tryParse(json['targetDate'] as String? ?? ''),
      contributions = (json['contributions'] as List? ?? [])
          .map(
            (row) =>
                SavingsContribution.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList();

  double get progress => target > 0 ? (current / target).clamp(0.0, 1.0) : 0;
  double get remaining => (target - current).clamp(0.0, double.infinity);
  bool get canDeposit => status == 'IN_PROGRESS';
  bool get overdue =>
      canDeposit &&
      targetDate != null &&
      DateTime.now().isAfter(
        DateTime(targetDate!.year, targetDate!.month, targetDate!.day + 1),
      );
}
