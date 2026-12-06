class AdminRun {
  final String id, source, status;
  final String? errorCode;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final int processed, skipped, failed;
  AdminRun.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      source = json['source'] as String,
      status = json['status'] as String,
      errorCode = json['errorCode'] as String?,
      startedAt = DateTime.parse(json['startedAt'] as String).toLocal(),
      finishedAt = json['finishedAt'] == null
          ? null
          : DateTime.parse(json['finishedAt'] as String).toLocal(),
      processed = json['processed'] as int,
      skipped = json['skipped'] as int,
      failed = json['failed'] as int;
}

class AdminJobHealth {
  final String source, health;
  final int intervalSeconds;
  final AdminRun? latestRun;
  AdminJobHealth.fromJson(Map<String, dynamic> json)
    : source = json['source'] as String,
      health = json['health'] as String,
      intervalSeconds = json['intervalSeconds'] as int,
      latestRun = json['latestRun'] == null
          ? null
          : AdminRun.fromJson(json['latestRun'] as Map<String, dynamic>);
}

class AdminMonitoringSummary {
  final DateTime generatedAt;
  final Map<String, int> runs, recurring;
  final int deliveryAttention;
  final List<AdminJobHealth> jobs;
  AdminMonitoringSummary.fromJson(Map<String, dynamic> json)
    : generatedAt = DateTime.parse(json['generatedAt'] as String).toLocal(),
      runs = (json['runs'] as Map<String, dynamic>).cast<String, int>(),
      recurring = (json['recurring'] as Map<String, dynamic>)
          .cast<String, int>(),
      deliveryAttention = json['deliveryAttention'] as int,
      jobs = (json['jobs'] as List)
          .map((row) => AdminJobHealth.fromJson(row as Map<String, dynamic>))
          .toList();
}

class AdminRecurringSchedule {
  final String id, frequency;
  final bool isActive, isDue;
  final DateTime nextExecutionDate;
  final DateTime? endDate;
  AdminRecurringSchedule.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      frequency = json['frequency'] as String,
      isActive = json['isActive'] as bool,
      isDue = json['isDue'] as bool,
      nextExecutionDate = DateTime.parse(json['nextExecutionDate'] as String)
          .toLocal(),
      endDate = json['endDate'] == null
          ? null
          : DateTime.parse(json['endDate'] as String).toLocal();
}

class AdminDeliveryIssue {
  final String id, status, category;
  final int attempts;
  final DateTime scheduledFor, nextAttemptAt;
  final DateTime? attemptedAt;
  AdminDeliveryIssue.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      status = json['status'] as String,
      category = (json['event'] as Map<String, dynamic>)['category'] as String,
      attempts = json['attempts'] as int,
      scheduledFor = DateTime.parse(
        (json['event'] as Map<String, dynamic>)['scheduledFor'] as String,
      ).toLocal(),
      nextAttemptAt = DateTime.parse(json['nextAttemptAt'] as String).toLocal(),
      attemptedAt = json['attemptedAt'] == null
          ? null
          : DateTime.parse(json['attemptedAt'] as String).toLocal();
}
