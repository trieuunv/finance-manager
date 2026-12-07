/// Calendar dates are stored without a zone. Requests use local day boundaries
/// converted to UTC so the last selected day includes evening transactions.
class TransactionFilters {
  final String search;
  final String? walletId, categoryId, type, startDate, endDate, currency;
  final List<String> tagIds;
  final double? minAmount, maxAmount;
  final String sortBy, sortOrder;

  const TransactionFilters({
    this.search = '',
    this.walletId,
    this.categoryId,
    this.type,
    this.startDate,
    this.endDate,
    this.currency,
    this.tagIds = const [],
    this.minAmount,
    this.maxAmount,
    this.sortBy = 'transactionDate',
    this.sortOrder = 'desc',
  });

  factory TransactionFilters.fromJson(Map<String, dynamic> json) =>
      TransactionFilters(
        search: json['search'] as String? ?? '',
        walletId: json['walletId'] as String?,
        categoryId: json['categoryId'] as String?,
        type: json['type'] as String?,
        startDate: json['startDate'] as String?,
        endDate: json['endDate'] as String?,
        currency: json['currency'] as String?,
        tagIds: json['tagIds'] is List
            ? (json['tagIds'] as List).whereType<String>().toList()
            : json['tagIds'] is String && (json['tagIds'] as String).isNotEmpty
            ? (json['tagIds'] as String).split(',')
            : const [],
        minAmount: (json['minAmount'] as num?)?.toDouble(),
        maxAmount: (json['maxAmount'] as num?)?.toDouble(),
        sortBy: json['sortBy'] as String? ?? 'transactionDate',
        sortOrder: json['sortOrder'] as String? ?? 'desc',
      );

  Map<String, dynamic> toJson() => {
    if (search.trim().isNotEmpty) 'search': search.trim(),
    if (walletId != null) 'walletId': walletId,
    if (categoryId != null) 'categoryId': categoryId,
    if (type != null) 'type': type,
    if (startDate != null) 'startDate': startDate,
    if (endDate != null) 'endDate': endDate,
    if (currency != null) 'currency': currency,
    if (tagIds.isNotEmpty) 'tagIds': tagIds,
    if (minAmount != null) 'minAmount': minAmount,
    if (maxAmount != null) 'maxAmount': maxAmount,
    'sortBy': sortBy,
    'sortOrder': sortOrder,
  };

  TransactionFilters change(Map<String, dynamic> changes) =>
      TransactionFilters.fromJson({...toJson(), ...changes});

  Map<String, String> toQuery() {
    final result = toJson().map((key, value) => MapEntry(key, '$value'));
    if (tagIds.isNotEmpty) result['tagIds'] = tagIds.join(',');
    for (final key in ['startDate', 'endDate']) {
      final value = result[key];
      if (value == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
        continue;
      }
      final date = DateTime.parse(value);
      final bound = key == 'endDate'
          ? DateTime(
              date.year,
              date.month,
              date.day + 1,
            ).subtract(const Duration(milliseconds: 1))
          : date;
      result[key] = bound.toUtc().toIso8601String();
    }
    return result;
  }

  int get advancedCount => [
    startDate,
    endDate,
    minAmount,
    maxAmount,
    currency,
    ...tagIds,
  ].where((value) => value != null).length;

  bool get isDefault =>
      search.isEmpty &&
      walletId == null &&
      categoryId == null &&
      type == null &&
      advancedCount == 0 &&
      tagIds.isEmpty &&
      sortBy == 'transactionDate' &&
      sortOrder == 'desc';
}

class SavedSearch {
  final String id, name;
  final TransactionFilters filters;
  const SavedSearch({
    required this.id,
    required this.name,
    required this.filters,
  });
  factory SavedSearch.fromJson(Map<String, dynamic> json) => SavedSearch(
    id: json['id'] as String,
    name: json['name'] as String,
    filters: TransactionFilters.fromJson(
      json['filters'] as Map<String, dynamic>,
    ),
  );
}
