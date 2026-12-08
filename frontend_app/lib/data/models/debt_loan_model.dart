class DebtPayment {
  DebtPayment.fromJson(Map<String, dynamic> json)
    : amount = (json['amount'] as num).toDouble(),
      date = DateTime.parse(json['paymentDate'] as String),
      walletName = (json['wallet'] as Map?)?['name'] as String? ?? '',
      note = json['note'] as String? ?? '';
  final double amount;
  final DateTime date;
  final String walletName;
  final String note;
}

class DebtLoan {
  DebtLoan.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      personName = json['personName'] as String,
      type = json['type'] as String,
      currency = json['currency'] as String? ?? 'VND',
      status = json['status'] as String,
      isTrackingOnly = json['isTrackingOnly'] as bool? ?? false,
      total = (json['totalAmount'] as num).toDouble(),
      remaining = (json['remainingAmount'] as num).toDouble(),
      interestRate = (json['interestRate'] as num? ?? 0).toDouble(),
      openingPaid = (json['openingPaidAmount'] as num? ?? 0).toDouble(),
      dueDate = DateTime.tryParse(json['dueDate'] as String? ?? ''),
      initialWalletId = json['initialWalletId'] as String?,
      initialWalletName = (json['initialWallet'] as Map?)?['name'] as String?,
      paymentCount =
          json['paymentCount'] as int? ??
          (json['payments'] as List? ?? []).length,
      payments = (json['payments'] as List? ?? [])
          .map((row) => DebtPayment.fromJson(Map<String, dynamic>.from(row)))
          .toList();
  final String id, personName, type, currency, status;
  final bool isTrackingOnly;
  final String? initialWalletId, initialWalletName;
  final double total, remaining, interestRate, openingPaid;
  final DateTime? dueDate;
  final int paymentCount;
  final List<DebtPayment> payments;
  bool get borrowed => type == 'BORROWED';
  double get paid => total - remaining;
  double get progress => total > 0 ? (paid / total).clamp(0, 1) : 0;
  bool get canDelete =>
      isTrackingOnly &&
      initialWalletId == null &&
      paymentCount == 0 &&
      remaining == total;
  bool get overdue {
    final now = DateTime.now();
    return remaining > 0 &&
        dueDate != null &&
        DateTime(
          dueDate!.year,
          dueDate!.month,
          dueDate!.day,
        ).isBefore(DateTime(now.year, now.month, now.day));
  }
}
