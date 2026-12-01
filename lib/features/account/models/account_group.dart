class AccountGroup {
  final int? id;
  final String name;
  final bool isDefault;

  const AccountGroup({this.id, required this.name, this.isDefault = false});

  factory AccountGroup.fromMap(Map<String, dynamic> map) => AccountGroup(
    id: (map['id'] as num?)?.toInt(),
    name: map['name'] as String,
    isDefault: (map['is_default'] as num?)?.toInt() == 1,
  );

  Map<String, dynamic> toMap() => {
    if (id != null) 'id': id,
    'name': name.trim(),
    'is_default': isDefault ? 1 : 0,
  };
}
