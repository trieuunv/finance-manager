class TagModel {
  final String id;
  final String name;
  final String color;
  final int usageCount;

  const TagModel({
    required this.id,
    required this.name,
    required this.color,
    this.usageCount = 0,
  });

  factory TagModel.fromJson(Map<String, dynamic> json) => TagModel(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    color: json['color'] as String? ?? '#2196F3',
    usageCount: (json['usageCount'] as num?)?.toInt() ?? 0,
  );
}
