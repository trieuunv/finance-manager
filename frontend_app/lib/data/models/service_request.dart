class ServiceRequest {
  final String id, userId, type, subject, status;
  final String? description, response, assignedToId;
  final int version;
  final DateTime createdAt, updatedAt;
  const ServiceRequest({
    required this.id,
    required this.userId,
    required this.type,
    required this.subject,
    required this.status,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.response,
    this.assignedToId,
  });
  bool get closed => status == 'RESOLVED' || status == 'REJECTED';
  factory ServiceRequest.fromJson(Map<String, dynamic> json) => ServiceRequest(
    id: json['id'] as String,
    userId: json['userId'] as String,
    type: json['type'] as String,
    subject: json['subject'] as String,
    status: json['status'] as String,
    version: json['version'] as int,
    createdAt: DateTime.parse(json['createdAt'] as String).toLocal(),
    updatedAt: DateTime.parse(json['updatedAt'] as String).toLocal(),
    description: json['description'] as String?,
    response: json['response'] as String?,
    assignedToId: json['assignedToId'] as String?,
  );
}
