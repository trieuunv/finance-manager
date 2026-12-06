class CategoryModel {
  final String id;
  final String? userId;
  final String name;
  final String icon;
  final String color;
  final String type; // EXPENSE, INCOME
  final String? parentId;
  final String? parentName;
  final bool isDefault;
  final bool isArchived;
  final DateTime? updatedAt;
  final List<CategoryModel> subCategories;

  CategoryModel({
    required this.id,
    this.userId,
    required this.name,
    required this.icon,
    required this.color,
    required this.type,
    this.parentId,
    this.parentName,
    required this.isDefault,
    this.isArchived = false,
    this.updatedAt,
    this.subCategories = const [],
  });

  factory CategoryModel.fromJson(Map<String, dynamic> json) {
    var subsJson = json['subCategories'] as List?;
    List<CategoryModel> subsList = subsJson != null
        ? subsJson.map((i) => CategoryModel.fromJson(i)).toList()
        : [];

    return CategoryModel(
      id: json['id'] ?? '',
      userId: json['userId'],
      name: json['name'] ?? '',
      icon: json['icon'] ?? 'category',
      color: json['color'] ?? '#38BDF8',
      type: json['type'] ?? 'EXPENSE',
      parentId: json['parentId'],
      parentName: (json['parent'] as Map<String, dynamic>?)?['name'] as String?,
      isDefault: json['isDefault'] ?? false,
      isArchived: json['isArchived'] ?? false,
      updatedAt: json['updatedAt'] == null
          ? null
          : DateTime.parse(json['updatedAt'] as String).toUtc(),
      subCategories: subsList,
    );
  }
}
