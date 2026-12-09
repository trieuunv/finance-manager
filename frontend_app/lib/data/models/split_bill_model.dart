class SplitShareModel {
  final String id;
  final String participantName;
  final double amount;
  final double paidAmount;
  final double outstanding;

  const SplitShareModel({
    required this.id,
    required this.participantName,
    required this.amount,
    required this.paidAmount,
    required this.outstanding,
  });

  factory SplitShareModel.fromJson(Map<String, dynamic> json) {
    final amount = (json['amount'] as num?)?.toDouble() ?? 0;
    final paid = (json['paidAmount'] as num?)?.toDouble() ?? 0;
    return SplitShareModel(
      id: json['id'] as String? ?? '',
      participantName: json['participantName'] as String? ?? '',
      amount: amount,
      paidAmount: paid,
      outstanding: (json['outstanding'] as num?)?.toDouble() ?? amount - paid,
    );
  }
}

class SplitBillModel {
  final String id;
  final String title;
  final String? walletId;
  final double totalAmount;
  final double myShare;
  final double outstanding;
  final DateTime billDate;
  final List<SplitShareModel> shares;

  const SplitBillModel({
    required this.id,
    required this.title,
    this.walletId,
    required this.totalAmount,
    required this.myShare,
    required this.outstanding,
    required this.billDate,
    required this.shares,
  });

  factory SplitBillModel.fromJson(Map<String, dynamic> json) => SplitBillModel(
    id: json['id'] as String? ?? '',
    title: json['title'] as String? ?? '',
    walletId: json['walletId'] as String?,
    totalAmount: (json['totalAmount'] as num?)?.toDouble() ?? 0,
    myShare: (json['myShare'] as num?)?.toDouble() ?? 0,
    outstanding: (json['outstanding'] as num?)?.toDouble() ?? 0,
    billDate: DateTime.tryParse(json['billDate'] as String? ?? '') ?? DateTime.now(),
    shares: (json['shares'] as List? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(SplitShareModel.fromJson)
        .toList(),
  );
}
