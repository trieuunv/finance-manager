import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool _zonesReady = false;
tz.Location recurringLocation(String zone) {
  if (!_zonesReady) {
    tzdata.initializeTimeZones();
    _zonesReady = true;
  }
  try {
    return tz.getLocation(zone);
  } catch (_) {
    return tz.UTC;
  }
}

DateTime recurringLocal(DateTime date, String zone) =>
    tz.TZDateTime.from(date, recurringLocation(zone));

class RecurringSchedule {
  RecurringSchedule.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      name = j['name'] as String? ?? 'Giao dịch định kỳ',
      walletId = j['walletId'] as String,
      categoryId = j['categoryId'] as String,
      walletName = (j['wallet'] as Map?)?['name'] as String? ?? '',
      categoryName = (j['category'] as Map?)?['name'] as String? ?? '',
      currency = j['currency'] as String? ?? 'VND',
      timeZone = j['timeZone'] as String? ?? 'UTC',
      type = j['type'] as String,
      frequency = j['frequency'] as String,
      amount = (j['amount'] as num).toDouble(),
      start = DateTime.parse(j['startDate'] as String),
      end = DateTime.tryParse(j['endDate'] as String? ?? ''),
      next = DateTime.parse(j['nextExecutionDate'] as String),
      active = j['isActive'] as bool,
      version = j['version'] as int? ?? 1,
      executionCount = j['executionCount'] as int? ?? 0,
      note = j['note'] as String? ?? '';
  final String id,
      name,
      walletId,
      categoryId,
      walletName,
      categoryName,
      currency,
      timeZone,
      type,
      frequency,
      note;
  final double amount;
  final DateTime start, next;
  final DateTime? end;
  final bool active;
  final int version, executionCount;
  bool get finished => end != null && next.isAfter(end!);
  String get status => finished
      ? 'FINISHED'
      : active
      ? 'ACTIVE'
      : 'PAUSED';
  bool get due => active && !finished && !next.isAfter(DateTime.now());
}

class RecurringExecution {
  RecurringExecution.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      scheduled = DateTime.parse(j['scheduledFor'] as String),
      attempted = DateTime.parse(j['attemptedAt'] as String),
      status = j['status'] as String,
      source = j['source'] as String,
      errorCode = j['errorCode'] as String?,
      amount = (j['amount'] as num).toDouble(),
      currency = j['currency'] as String,
      type = j['type'] as String,
      walletName = j['walletName'] as String,
      categoryName = j['categoryName'] as String,
      note = j['note'] as String? ?? '',
      transactionId = j['transactionId'] as String?;
  final String id,
      status,
      source,
      currency,
      type,
      walletName,
      categoryName,
      note;
  final String? errorCode, transactionId;
  final double amount;
  final DateTime scheduled, attempted;
}
